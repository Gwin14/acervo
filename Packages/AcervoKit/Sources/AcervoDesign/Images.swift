import AcervoKit
import CryptoKit
import SwiftUI

public struct LoadedCover: @unchecked Sendable {
    public let image: CGImage
    /// Product photos on a plain sweep: its colour at the top and at the bottom, so the card can continue it.
    public let backdrop: (top: HexColor, bottom: HexColor)?
}

@MainActor
public final class CoverCache {
    public static let shared = CoverCache()
    private final class Box { let cover: LoadedCover; init(_ c: LoadedCover) { cover = c } }
    private let cache = NSCache<NSString, Box>()

    init() { cache.totalCostLimit = 180 * 1024 * 1024 }

    static func bucket(_ pixels: CGFloat) -> Int { pixels <= 420 ? 420 : pixels <= 760 ? 760 : pixels <= 1300 ? 1300 : 2000 }

    func cached(_ id: UUID, _ bucket: Int) -> LoadedCover? { cache.object(forKey: "\(id)-\(bucket)" as NSString)?.cover }

    /// Any size already in memory beats an empty frame.
    func nearest(_ id: UUID, _ bucket: Int) -> LoadedCover? {
        cached(id, bucket) ?? [2000, 1300, 760, 420].lazy.compactMap { self.cached(id, $0) }.first
    }

    func store(_ cover: LoadedCover, _ id: UUID, _ bucket: Int) {
        cache.setObject(Box(cover), forKey: "\(id)-\(bucket)" as NSString, cost: cover.image.bytesPerRow * cover.image.height)
    }

    /// Shows a picture that is not in the library yet, under the id of the card that wants it.
    public func adopt(_ image: CGImage, for id: UUID) {
        store(LoadedCover(image: image, backdrop: Self.backdrop(image)), id, Self.bucket(CGFloat(max(image.width, image.height))))
    }

    public func image(for id: UUID) -> CGImage? { nearest(id, 760)?.image }

    public func forget(_ id: UUID) { for b in [420, 760, 1300, 2000] { cache.removeObject(forKey: "\(id)-\(b)" as NSString) } }

    @concurrent
    nonisolated static func read(_ id: UUID, _ bucket: Int) async -> LoadedCover? { readNow(id, bucket) }

    nonisolated static func readNow(_ id: UUID, _ bucket: Int) -> LoadedCover? {
        guard CoverStore.exists(id), let image = CoverImage.downsample(CoverStore.url(for: id), maxPixel: bucket) else { return nil }
        return LoadedCover(image: image, backdrop: backdrop(image))
    }

    /// Samples the border. A product on a white sweep has light, even edges all around.
    nonisolated static func backdrop(_ image: CGImage) -> (top: HexColor, bottom: HexColor)? {
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(.init(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: n, height: n))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        func color(_ x: Int, _ y: Int) -> HexColor { let i = (y * n + x) * 4; return HexColor(r: Double(px[i]) / 255, g: Double(px[i + 1]) / 255, b: Double(px[i + 2]) / 255) }
        func mean(_ c: [HexColor]) -> HexColor { HexColor(r: c.map(\.r).reduce(0, +) / Double(c.count), g: c.map(\.g).reduce(0, +) / Double(c.count), b: c.map(\.b).reduce(0, +) / Double(c.count)) }
        var light = 0, total = 0
        for y in 0..<n { for x in 0..<n where x == 0 || y == 0 || x == n - 1 || y == n - 1 {
            let c = color(x, y)
            total += 1
            if min(c.r, c.g, c.b) > 0.88 { light += 1 }
        } }
        guard Double(light) / Double(total) > 0.8 else { return nil }
        return (mean((0..<n).map { color($0, 0) }), mean((0..<n).map { color($0, n - 1) }))
    }
}

extension EnvironmentValues {
    /// Widgets render once, so covers must be read in place.
    @Entry public var readsCoversInPlace = false
}

/// The stored cover of an item. Draws `placeholder` until the bitmap arrives.
struct Cover<Placeholder: View>: View {
    let model: CardModel
    let width: CGFloat
    var fits = false
    var melts = false
    @ViewBuilder var placeholder: Placeholder

    @Environment(\.displayScale) private var scale
    @Environment(\.readsCoversInPlace) private var inPlace
    @State private var loaded: LoadedCover?
    @State private var version = 0

    var body: some View {
        let bucket = CoverCache.bucket(width * scale * (model.aspect > 1.3 ? 1.2 : 1))
        let cover = loaded ?? CoverCache.shared.nearest(model.id, bucket) ?? (inPlace && model.hasCover ? CoverCache.readNow(model.id, min(bucket, 760)) : nil)
        ZStack {
            if let cover {
                let sweep = melts ? cover.backdrop : nil, plain = sweep != nil
                ZStack {
                    if let sweep { LinearGradient(colors: [Color(sweep.top), Color(sweep.bottom)], startPoint: .top, endPoint: .bottom) } else { Color.clear }
                }
                // A tall photo in a wide frame loses its feet, never its head.
                .overlay(alignment: cover.image.height > cover.image.width && !fits && !plain ? .top : .center) {
                    Image(decorative: cover.image, scale: scale)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: fits || plain ? .fit : .fill)
                        .padding(plain ? width * 0.05 : 0)
                }
                .clipped()
            } else {
                placeholder
            }
        }
        .task(id: "\(model.id)\(model.hasCover)\(bucket)\(version)") {
            guard model.hasCover, !inPlace else { loaded = nil; return }
            if let hit = CoverCache.shared.cached(model.id, bucket) { loaded = hit; return }
            if let read = await CoverCache.read(model.id, bucket), !Task.isCancelled {
                CoverCache.shared.store(read, model.id, bucket)
                loaded = read
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .acervoCoverChanged)) { note in
            guard note.object as? UUID == model.id else { return }
            CoverCache.shared.forget(model.id)
            loaded = nil
            version += 1
        }
    }
}

/// Icons, avatars, feed artwork and reader images, kept on disk so they show offline.
@MainActor
public final class RemoteImages {
    public static let shared = RemoteImages()
    private let cache = NSCache<NSString, CGImage>()
    private var inFlight: [String: Task<CGImage?, Never>] = [:]
    nonisolated static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "RemoteImages")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    init() { cache.totalCostLimit = 90 * 1024 * 1024 }

    public func cached(_ url: URL, _ pixels: Int) -> CGImage? { cache.object(forKey: "\(pixels)\(url.absoluteString)" as NSString) }

    public func image(_ url: URL, maxPixel: Int) async -> CGImage? {
        let key = "\(maxPixel)\(url.absoluteString)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let running = inFlight[key] { return await running.value }
        let task = Task { @concurrent () -> CGImage? in
            let name = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
            let file = Self.folder.appending(path: name)
            if let data = try? Data(contentsOf: file), let image = CoverImage.downsample(data, maxPixel: maxPixel) { return image }
            #if DEBUG && targetEnvironment(simulator)
            // Pictures of the App Store library live on disk.
            if url.isFileURL { return (try? Data(contentsOf: url)).flatMap { CoverImage.downsample($0, maxPixel: maxPixel) } }
            #endif
            guard let data = await MetadataService.shared.image(at: url), let image = CoverImage.downsample(data, maxPixel: maxPixel) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image { cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height) }
        return image
    }

    public static func clearDisk() {
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
    }

    public static var diskBytes: Int { CoverStore.bytes(in: folder) }
}

public struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    let maxPixel: Int
    let mode: ContentMode
    let placeholder: Placeholder
    @State private var image: CGImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ url: URL?, maxPixel: Int = 400, contentMode: ContentMode = .fill, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url; self.maxPixel = maxPixel; self.mode = contentMode; self.placeholder = placeholder()
    }

    public var body: some View {
        ZStack {
            if let shown = image ?? url.flatMap({ RemoteImages.shared.cached($0, maxPixel) }) {
                Image(decorative: shown, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: mode).transition(.opacity)
            } else {
                placeholder
            }
        }
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = RemoteImages.shared.cached(url, maxPixel) { image = hit; return }
            let found = await RemoteImages.shared.image(url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : Motion.quick) { image = found }
        }
    }
}

/// Favicon with a lettered fallback.
public struct SiteIcon: View {
    let url: URL?
    let name: String
    let size: CGFloat
    public init(url: URL?, name: String, size: CGFloat) { self.url = url; self.name = name; self.size = size }

    public var body: some View {
        RemoteImage(url, maxPixel: 128, contentMode: .fit) {
            ZStack {
                Color(Cloth.color(name.unicodeScalars.reduce(7) { ($0 &* 31) &+ Int($1.value) }))
                Text(name.first.map { String($0).uppercased() } ?? "·").font(.system(size: size * 0.56, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}
