import Foundation
import SwiftData

public enum ItemState: String, Codable, Sendable {
    /// Saved, metadata still on its way.
    case pending
    case ready
    /// Saved, but the page could not be read. The link itself is safe.
    case failed
}

@Model
public final class Item {
    #Index<Item>([\.createdAt], [\.kindRaw], [\.normalizedURL])

    @Attribute(.unique) public var id: UUID
    public var urlString: String?
    public var normalizedURL: String?
    public var kindRaw: String
    public var kindIsManual: Bool
    public var stateRaw: String

    public var title: String
    public var subtitle: String
    public var excerpt: String
    public var summary: String
    /// Free text: note contents, post text or a code snippet.
    public var body: String
    /// A private remark the person wrote about the item.
    public var remark: String
    public var siteName: String
    public var host: String

    public var tagsJoined: String
    public var collectionKeys: String

    public var coverURLString: String?
    /// The cover came from the person (photo, screenshot) and must sync as a file.
    public var ownsCover: Bool
    public var coverAspect: Double
    public var paletteHex: String
    public var iconURLString: String?
    public var metaData: Data?
    public var highlightsData: Data?

    public var createdAt: Date
    public var updatedAt: Date
    public var openedAt: Date?
    public var deletedAt: Date?
    public var isFavorite: Bool
    public var isArchived: Bool
    public var isLater: Bool
    public var progress: Double
    public var hasOfflineCopy: Bool

    public var searchText: String

    /// Empty for the personal library, otherwise the shared collection zone.
    public var zoneKey: String
    public var recordSystemFields: Data?
    public var needsUpload: Bool

    public init(
        id: UUID = UUID(),
        url: URL? = nil,
        kind: ItemKind = .link,
        title: String = "",
        body: String = "",
        createdAt: Date = .now
    ) {
        self.id = id
        self.urlString = url?.absoluteString
        self.normalizedURL = url.map { URLNormalizer.key(for: $0) }
        self.kindRaw = kind.rawValue
        self.kindIsManual = false
        self.stateRaw = (url == nil ? ItemState.ready : .pending).rawValue
        self.title = title
        self.subtitle = ""
        self.excerpt = ""
        self.summary = ""
        self.body = body
        self.remark = ""
        self.siteName = ""
        self.host = url.map { URLNormalizer.displayHost($0) } ?? ""
        self.tagsJoined = ""
        self.collectionKeys = ""
        self.coverURLString = nil
        self.ownsCover = false
        self.coverAspect = 0
        self.paletteHex = ""
        self.iconURLString = nil
        self.metaData = nil
        self.highlightsData = nil
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.openedAt = nil
        self.deletedAt = nil
        self.isFavorite = false
        self.isArchived = false
        self.isLater = false
        self.progress = 0
        self.hasOfflineCopy = false
        self.searchText = ""
        self.zoneKey = ""
        self.recordSystemFields = nil
        self.needsUpload = true
        refreshSearchText()
    }
}

extension Item {
    public var url: URL? { urlString.flatMap(URL.init(string:)) }
    public var coverURL: URL? { coverURLString.flatMap(URL.init(string:)) }
    public var iconURL: URL? { iconURLString.flatMap(URL.init(string:)) }

    public var kind: ItemKind {
        get { ItemKind(rawValue: kindRaw) ?? .link }
        set { kindRaw = newValue.rawValue }
    }

    public var state: ItemState {
        get { ItemState(rawValue: stateRaw) ?? .ready }
        set { stateRaw = newValue.rawValue }
    }

    public var meta: ItemMeta {
        get { metaData.flatMap { try? JSONDecoder.acervo.decode(ItemMeta.self, from: $0) } ?? ItemMeta() }
        set { metaData = try? JSONEncoder.acervo.encode(newValue) }
    }

    public var highlights: [Highlight] {
        get { highlightsData.flatMap { try? JSONDecoder.acervo.decode([Highlight].self, from: $0) } ?? [] }
        set { highlightsData = newValue.isEmpty ? nil : try? JSONEncoder.acervo.encode(newValue) }
    }

    public var tags: [String] {
        get { JoinedKeys.split(tagsJoined) }
        set { tagsJoined = JoinedKeys.join(newValue.map(\.asTag)) }
    }

    public var collectionIDs: [UUID] {
        get { JoinedKeys.split(collectionKeys).compactMap(UUID.init(uuidString:)) }
        set { collectionKeys = JoinedKeys.join(newValue.map(\.uuidString)) }
    }

    public var palette: [HexColor] {
        get { paletteHex.split(separator: ",").compactMap { HexColor(String($0)) } }
        set { paletteHex = newValue.map(\.hex).joined(separator: ",") }
    }

    public var displayTitle: String {
        if let t = title.nilIfBlank { return t }
        if let b = body.nilIfBlank { return b.truncated(to: 80) }
        if !host.isEmpty { return host }
        return String(localized: "Sem título")
    }

    public var isInTrash: Bool { deletedAt != nil }

    /// Call after any change made by the person so it syncs and stays findable.
    public func touch(_ date: Date = .now) {
        updatedAt = date
        needsUpload = true
        refreshSearchText()
    }

    public func refreshSearchText() {
        let meta = self.meta
        var parts = [title, subtitle, excerpt, summary, body, remark, siteName, host, kind.title, kind.pluralTitle]
        parts += tags
        parts += meta.genres ?? []
        parts += meta.cast ?? []
        parts += [meta.director, meta.handle, meta.publisher, meta.programmingLanguage, meta.recognizedText].compactMap(\.self)
        parts += highlights.map(\.text)
        parts += palette.prefix(3).map(\.familyName)
        searchText = parts.filter { !$0.isEmpty }.joined(separator: " ").truncated(to: 12_000).folded
    }

    public func add(tags new: [String]) {
        tags = tags + new
    }
}

extension JSONDecoder {
    public static var acervo: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

extension JSONEncoder {
    public static var acervo: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
