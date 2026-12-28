import Foundation

/// A light picture of the library for widgets and the share sheet, so they
/// never open the database.
public struct LibrarySnapshot: Codable, Sendable {
    public struct Entry: Codable, Sendable, Identifiable, Hashable {
        public var id: UUID
        public var kind: ItemKind
        public var title: String
        public var subtitle: String
        public var siteName: String
        public var body: String
        public var urlString: String?
        public var palette: [HexColor]
        public var aspect: Double
        public var createdAt: Date
        public var meta: ItemMeta

        public init(id: UUID, kind: ItemKind, title: String, subtitle: String = "", siteName: String = "", body: String = "", urlString: String? = nil,
                    palette: [HexColor] = [], aspect: Double = 0, createdAt: Date = .now, meta: ItemMeta = ItemMeta()) {
            self.id = id; self.kind = kind; self.title = title; self.subtitle = subtitle; self.siteName = siteName; self.body = body
            self.urlString = urlString; self.palette = palette; self.aspect = aspect; self.createdAt = createdAt; self.meta = meta
        }
    }

    public struct Shelf: Codable, Sendable, Identifiable, Hashable {
        public var id: UUID
        public var name: String
        public var symbol: String
        public var isShared: Bool
        public init(id: UUID, name: String, symbol: String, isShared: Bool) {
            self.id = id; self.name = name; self.symbol = symbol; self.isShared = isShared
        }
    }

    public var recent: [Entry]
    public var later: [Entry]
    public var rediscover: [Entry]
    public var shelves: [Shelf]
    public var topTags: [String]
    public var total: Int
    public var writtenAt: Date

    public init(recent: [Entry] = [], later: [Entry] = [], rediscover: [Entry] = [], shelves: [Shelf] = [], topTags: [String] = [], total: Int = 0) {
        self.recent = recent
        self.later = later
        self.rediscover = rediscover
        self.shelves = shelves
        self.topTags = topTags
        self.total = total
        self.writtenAt = .now
    }

    public static func load() -> LibrarySnapshot {
        (try? Data(contentsOf: AppGroup.snapshot)).flatMap { try? JSONDecoder.acervo.decode(LibrarySnapshot.self, from: $0) } ?? LibrarySnapshot()
    }

    public func write() {
        guard let data = try? JSONEncoder.acervo.encode(self) else { return }
        try? data.write(to: AppGroup.snapshot, options: .atomic)
    }
}

extension LibrarySnapshot.Entry {
    public init(_ item: Item) {
        var meta = item.meta
        meta.openGraph = nil
        meta.recognizedText = nil
        self.init(id: item.id, kind: item.kind, title: item.displayTitle, subtitle: item.subtitle, siteName: item.siteName, body: String(item.body.prefix(400)),
                  urlString: item.urlString, palette: item.palette, aspect: item.coverAspect, createdAt: item.createdAt, meta: meta)
    }
}
