import Foundation
import SwiftData

public enum FeedKind: String, Codable, Sendable, CaseIterable {
    case articles, videos, podcast

    public var title: String {
        switch self {
        case .articles: String(localized: "Leituras")
        case .videos: String(localized: "Canais")
        case .podcast: String(localized: "Podcasts")
        }
    }

    public var symbol: String {
        switch self {
        case .articles: "newspaper"
        case .videos: "play.rectangle"
        case .podcast: "mic"
        }
    }
}

@Model
public final class Feed {
    @Attribute(.unique) public var id: UUID
    public var urlString: String
    public var siteURLString: String?
    public var title: String
    public var detail: String
    public var iconURLString: String?
    public var kindRaw: String
    public var createdAt: Date
    public var updatedAt: Date
    public var fetchedAt: Date?
    public var etag: String?
    public var lastModified: String?
    public var lastError: String?
    public var recordSystemFields: Data?
    public var needsUpload: Bool

    public init(id: UUID = UUID(), url: URL, title: String, kind: FeedKind = .articles) {
        self.id = id
        self.urlString = url.absoluteString
        self.siteURLString = nil
        self.title = title
        self.detail = ""
        self.iconURLString = nil
        self.kindRaw = kind.rawValue
        self.createdAt = .now
        self.updatedAt = .now
        self.fetchedAt = nil
        self.etag = nil
        self.lastModified = nil
        self.lastError = nil
        self.recordSystemFields = nil
        self.needsUpload = true
    }

    public var url: URL? { URL(string: urlString) }
    public var siteURL: URL? { siteURLString.flatMap(URL.init(string:)) }
    public var iconURL: URL? { iconURLString.flatMap(URL.init(string:)) }
    public var kind: FeedKind {
        get { FeedKind(rawValue: kindRaw) ?? .articles }
        set { kindRaw = newValue.rawValue }
    }
}

@Model
public final class FeedEntry {
    #Index<FeedEntry>([\.publishedAt], [\.feedID])

    /// `feedID|guid`, so refreshing never duplicates.
    @Attribute(.unique) public var key: String
    public var feedID: UUID
    public var title: String
    public var urlString: String?
    public var author: String
    public var excerpt: String
    public var contentHTML: String?
    public var imageURLString: String?
    public var audioURLString: String?
    public var videoID: String?
    public var durationSeconds: Int
    public var publishedAt: Date
    public var isRead: Bool
    public var progress: Double
    public var savedItemID: UUID?

    public init(feedID: UUID, parsed: ParsedEntry) {
        self.key = Self.key(feedID: feedID, guid: parsed.guid)
        self.feedID = feedID
        self.title = parsed.title
        self.urlString = parsed.url?.absoluteString
        self.author = parsed.author
        self.excerpt = parsed.excerpt
        self.contentHTML = parsed.contentHTML
        self.imageURLString = parsed.imageURL?.absoluteString
        self.audioURLString = parsed.audioURL?.absoluteString
        self.videoID = parsed.videoID
        self.durationSeconds = parsed.durationSeconds
        self.publishedAt = parsed.publishedAt
        self.isRead = false
        self.progress = 0
        self.savedItemID = nil
    }

    public static func key(feedID: UUID, guid: String) -> String { "\(feedID.uuidString)|\(guid)" }

    public var url: URL? { urlString.flatMap(URL.init(string:)) }
    public var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    public var audioURL: URL? { audioURLString.flatMap(URL.init(string:)) }
}
