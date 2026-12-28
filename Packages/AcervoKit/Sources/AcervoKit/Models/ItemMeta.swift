import Foundation

/// Kind specific facts. Everything is optional so older archives keep decoding.
public struct ItemMeta: Codable, Sendable, Hashable {
    public var price: String?
    public var rating: Double?
    public var ratingScale: Double?
    public var year: Int?
    public var durationSeconds: Int?
    public var isbn: String?
    public var publisher: String?
    public var pageCount: Int?
    public var platform: String?
    public var programmingLanguage: String?
    public var stars: Int?
    public var forks: Int?
    /// 30 second preview or full episode audio.
    public var audioURL: String?
    public var audioIsPreview: Bool?
    /// Provider + identifier used by the native player shell, e.g. `youtube:abc`.
    public var embed: String?
    public var trackCount: Int?
    public var genres: [String]?
    public var director: String?
    public var cast: [String]?
    public var avatarURL: String?
    public var handle: String?
    public var network: String?
    public var publishedAt: Date?
    public var readingMinutes: Int?
    public var feedURLs: [String]?
    public var themeColor: String?
    public var recognizedText: String?
    /// Every Open Graph, Twitter Card and article tag found on the page.
    public var openGraph: [String: String]?

    public init() {}

    public var durationText: String? {
        guard let durationSeconds, durationSeconds > 0 else { return nil }
        let h = durationSeconds / 3600, m = (durationSeconds % 3600) / 60, s = durationSeconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "2h 19min", the way a cinema prints it.
    public var runtimeText: String? {
        guard let durationSeconds, durationSeconds >= 60 else { return nil }
        let h = durationSeconds / 3600, m = (durationSeconds % 3600) / 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)min"
    }

    public var ratingText: String? {
        guard let rating, rating > 0 else { return nil }
        return rating.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Fills the gaps in `self` using `other`, never overwriting known facts.
    public mutating func fill(from other: ItemMeta) {
        price = price ?? other.price
        if rating == nil { rating = other.rating; ratingScale = other.ratingScale }
        year = year ?? other.year
        durationSeconds = durationSeconds ?? other.durationSeconds
        isbn = isbn ?? other.isbn
        publisher = publisher ?? other.publisher
        pageCount = pageCount ?? other.pageCount
        platform = platform ?? other.platform
        programmingLanguage = programmingLanguage ?? other.programmingLanguage
        stars = stars ?? other.stars
        forks = forks ?? other.forks
        if audioURL == nil { audioURL = other.audioURL; audioIsPreview = other.audioIsPreview }
        embed = embed ?? other.embed
        trackCount = trackCount ?? other.trackCount
        genres = genres ?? other.genres
        director = director ?? other.director
        cast = cast ?? other.cast
        avatarURL = avatarURL ?? other.avatarURL
        handle = handle ?? other.handle
        network = network ?? other.network
        publishedAt = publishedAt ?? other.publishedAt
        readingMinutes = readingMinutes ?? other.readingMinutes
        feedURLs = feedURLs ?? other.feedURLs
        themeColor = themeColor ?? other.themeColor
        recognizedText = recognizedText ?? other.recognizedText
        openGraph = openGraph ?? other.openGraph
    }
}

public struct Highlight: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var text: String
    public var blockIndex: Int
    public var createdAt: Date

    public init(id: UUID = UUID(), text: String, blockIndex: Int, createdAt: Date = .now) {
        self.id = id
        self.text = text
        self.blockIndex = blockIndex
        self.createdAt = createdAt
    }
}
