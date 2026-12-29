import AcervoKit
import CoreGraphics
import Foundation
import Observation

/// Everything an object needs to draw itself, decoupled from the database so
/// widgets and the share sheet can draw the same objects.
public struct CardModel: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String
    public var subtitle: String
    public var site: String
    public var host: String
    public var body: String
    public var excerpt: String
    public var palette: [HexColor]
    public var aspect: Double
    public var hasCover: Bool
    public var iconURL: URL?
    public var createdAt: Date
    public var progress: Double
    public var isFavorite: Bool
    public var isPending: Bool
    public var meta: ItemMeta

    public init(id: UUID = UUID(), kind: ItemKind, title: String, subtitle: String = "", site: String = "", host: String = "", body: String = "", excerpt: String = "",
                palette: [HexColor] = [], aspect: Double = 0, hasCover: Bool = false, iconURL: URL? = nil, createdAt: Date = .now, progress: Double = 0,
                isFavorite: Bool = false, isPending: Bool = false, meta: ItemMeta = ItemMeta()) {
        self.id = id; self.kind = kind; self.title = title; self.subtitle = subtitle; self.site = site; self.host = host; self.body = body
        self.excerpt = excerpt; self.palette = palette; self.aspect = aspect; self.hasCover = hasCover; self.iconURL = iconURL
        self.createdAt = createdAt; self.progress = progress; self.isFavorite = isFavorite; self.isPending = isPending; self.meta = meta
    }

    public init(_ e: LibrarySnapshot.Entry) {
        self.init(id: e.id, kind: e.kind, title: e.title, subtitle: e.subtitle, site: e.siteName,
                  host: e.urlString.flatMap(URL.init(string:)).map(URLNormalizer.displayHost) ?? "", body: e.body, palette: e.palette, aspect: e.aspect,
                  hasCover: CoverStore.exists(e.id), createdAt: e.createdAt, meta: e.meta)
    }

    public init(_ item: Item) {
        var meta = item.meta
        meta.openGraph = nil
        self.init(id: item.id, kind: item.kind, title: item.displayTitle, subtitle: item.subtitle, site: item.siteName, host: item.host,
                  body: String(item.body.prefix(700)), excerpt: String((item.excerpt.isEmpty ? item.summary : item.excerpt).prefix(400)), palette: item.palette, aspect: item.coverAspect,
                  hasCover: CoverStore.exists(item.id), iconURL: item.iconURL, createdAt: item.createdAt, progress: item.progress,
                  isFavorite: item.isFavorite, isPending: item.state == .pending, meta: meta)
    }

    /// Only the fields that decide the height. Cheap enough to run over the whole library.
    public init(estimating item: Item) {
        self.init(id: item.id, kind: item.kind, title: item.title, body: item.kind == .note || item.kind == .social ? item.body : "", aspect: item.coverAspect, hasCover: item.coverAspect > 0)
    }

    /// Decoding metadata for every visible card on every scroll frame adds up.
    public static func cached(_ item: Item) -> CardModel {
        let cache = ModelCache.shared
        cache.watch(item.id)
        if let hit = cache.models[item.id], hit.stamp == item.updatedAt, hit.model.title == item.displayTitle { return hit.model }
        let model = CardModel(item)
        cache.models[item.id] = (item.updatedAt, model)
        return model
    }

    public static func forget(_ id: UUID) { ModelCache.shared.forget(id) }

    var seed: Int { title.unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) } & 0xFFFF_FFFF }

    /// Colour of the object itself when the cover does not decide it.
    public var tint: HexColor { palette.first ?? Cloth.color(seed) }

    public var siteLabel: String { site.isEmpty ? host : site }
}

private final class ModelCache {
    static let shared = ModelCache()
    var models: [UUID: (stamp: Date, model: CardModel)] = [:]
    private var arrivals: [UUID: Arrival] = [:]

    /// Pictures arrive after the item, which itself does not change. Cards on screen look here to be drawn again.
    @Observable final class Arrival { var count = 0 }

    init() {
        NotificationCenter.default.addObserver(forName: .acervoCoverChanged, object: nil, queue: .main) { note in
            guard let id = note.object as? UUID else { return }
            MainActor.assumeIsolated { ModelCache.shared.forget(id) }
        }
    }

    func watch(_ id: UUID) {
        let a = arrivals[id] ?? Arrival()
        arrivals[id] = a
        _ = a.count
    }

    func forget(_ id: UUID) {
        models[id] = nil
        arrivals[id]?.count += 1
    }
}

/// Bookbinding cloth shades for things that arrive without a cover.
enum Cloth {
    static let shades = ["#7A2E2A", "#20435C", "#2F5D50", "#B98429", "#4B3B52", "#8C5A3C", "#3C4A52", "#A4483B", "#5C6B3A", "#26333A"].compactMap { HexColor($0) }
    static func color(_ seed: Int) -> HexColor { shades[abs(seed) % shades.count] }
}

/// Height over width for each object, used to balance columns before layout.
public enum ObjectMetrics {
    public static func ratio(_ m: CardModel) -> CGFloat {
        let a = m.hasCover && m.aspect > 0 ? m.aspect : 0
        switch m.kind {
        case .music: return 0.87
        case .podcast: return 0.64
        case .book: return 0.86 / clamp(a == 0 ? 0.67 : a, 0.6, 0.82) + 0.04
        case .movie: return 1 / posterAspect(a) + 0.36
        case .video: return isVertical(a) ? 1.35 : 1 / clamp(a == 0 ? 1.78 : a, 1.3, 2) + 0.18
        case .game: return cartridgeLabel(a) + 0.32
        case .product: return 1 / clamp(a == 0 ? 1 : a, 0.72, 1.4)
        case .image: return 1 / clamp(a == 0 ? 1 : a, 0.5, 2.1)
        case .code: return 1.03
        case .link: return m.hasCover ? 0.9 : 0.68
        case .article:
            let head = CGFloat(min(m.title.count, 110)) / 20 * 0.1
            return (a > 0 ? 0.88 / clamp(a, 1.2, 2) : 0) + head + (a > 0 ? 0.42 : 0.72)
        case .social:
            let text = CGFloat(min(max(m.body.count, m.title.count), 240)) / 27 * 0.085
            return 0.42 + text + (a > 0 ? 0.88 / clamp(a, 0.8, 1.9) : 0)
        case .note:
            return 0.32 + CGFloat(noteLines(m)) * 0.092
        }
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> CGFloat { CGFloat(min(max(v, lo), hi)) }
    static func posterAspect(_ a: Double) -> CGFloat { a == 0 ? 0.67 : a > 1.1 ? clamp(a, 1.2, 1.8) : clamp(a, 0.62, 0.8) }
    static func isVertical(_ a: Double) -> Bool { a > 0 && a < 0.9 }
    static func cartridgeLabel(_ a: Double) -> CGFloat { a == 0 ? 0.62 : 0.86 / clamp(a, 0.86, 1.75) }
    static func noteLines(_ m: CardModel) -> Int {
        let lines = m.body.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + max(1, ($1.count + 27) / 28) }
        return min(max(lines, 3), 11)
    }
}
