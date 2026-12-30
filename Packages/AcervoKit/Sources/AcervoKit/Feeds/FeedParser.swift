import Foundation

public struct ParsedEntry: Sendable, Hashable {
    public var guid = ""
    public var title = ""
    public var url: URL?
    public var author = ""
    public var excerpt = ""
    public var contentHTML: String?
    public var imageURL: URL?
    public var audioURL: URL?
    public var videoID: String?
    public var durationSeconds = 0
    public var publishedAt = Date.distantPast

    public init() {}
}

public struct ParsedFeed: Sendable {
    public var title = ""
    public var detail = ""
    public var siteURL: URL?
    public var iconURL: URL?
    public var entries: [ParsedEntry] = []

    public var kind: FeedKind {
        if !entries.isEmpty, entries.count(where: { $0.videoID != nil }) * 2 > entries.count { return .videos }
        if !entries.isEmpty, entries.count(where: { $0.audioURL != nil }) * 2 > entries.count { return .podcast }
        return .articles
    }
}

public enum FeedError: Error, LocalizedError, Sendable {
    case notAFeed, notFound
    public var errorDescription: String? {
        switch self {
        case .notAFeed: String(localized: "Este endereço não devolveu um feed válido.")
        case .notFound: String(localized: "Não encontramos um feed nesta página.")
        }
    }
}

/// RSS 2.0, RSS 1.0, Atom and JSON Feed.
public enum FeedParser {
    public static func parse(_ data: Data, url: URL) throws -> ParsedFeed {
        let start = data.first { $0 != 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 }
        if start == 0x7B { return try parseJSON(data, url: url) }
        let delegate = XMLDelegate(base: url)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        guard delegate.sawFeed else { throw FeedError.notAFeed }
        var feed = delegate.feed
        feed.entries = feed.entries.map { finish($0, base: url) }
        if feed.title.isEmpty { feed.title = URLNormalizer.displayHost(feed.siteURL ?? url) }
        return feed
    }

    private static func finish(_ entry: ParsedEntry, base: URL) -> ParsedEntry {
        var e = entry
        if e.guid.isEmpty { e.guid = e.url?.absoluteString ?? e.title }
        let html = e.contentHTML ?? e.excerpt
        if html.contains("<") {
            let root = HTMLParser.parse(html)
            if e.imageURL == nil, let img = root.all("img").first(where: { ($0["width"].flatMap { Double($0) } ?? 200) > 60 }) {
                e.imageURL = img["src"].flatMap { PageMetadataExtractor.absolute($0, base: e.url ?? base) }
            }
            if e.contentHTML == nil, html.count > 900 { e.contentHTML = html }
            e.excerpt = (e.excerpt.contains("<") ? HTMLParser.parse(e.excerpt).innerText : e.excerpt.collapsedWhitespace).nilIfBlank ?? root.innerText
        }
        // Video descriptions carry chapters, one per line.
        e.excerpt = e.videoID != nil ? HTMLEntities.decode(e.excerpt).trimmingCharacters(in: .whitespacesAndNewlines).truncated(to: 5000) : HTMLEntities.decode(e.excerpt).collapsedWhitespace.truncated(to: 320)
        e.title = HTMLEntities.decode(e.title).collapsedWhitespace
        if e.title.isEmpty { e.title = e.excerpt.truncated(to: 90) }
        if e.publishedAt == .distantPast { e.publishedAt = .now }
        if e.videoID == nil, let u = e.url { e.videoID = YouTube.videoID(in: u) }
        if let v = e.videoID, e.imageURL == nil { e.imageURL = YouTube.fallbackThumbnail(v) }
        return e
    }

    private static func parseJSON(_ data: Data, url: URL) throws -> ParsedFeed {
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let items = j["items"] as? [[String: Any]] else { throw FeedError.notAFeed }
        var feed = ParsedFeed()
        feed.title = j["title"] as? String ?? URLNormalizer.displayHost(url)
        feed.detail = j["description"] as? String ?? ""
        feed.siteURL = (j["home_page_url"] as? String).flatMap(URL.init(string:))
        feed.iconURL = ((j["icon"] ?? j["favicon"]) as? String).flatMap(URL.init(string:))
        feed.entries = items.map { i in
            var e = ParsedEntry()
            e.guid = i["id"].map { "\($0)" } ?? ""
            e.title = i["title"] as? String ?? ""
            e.url = ((i["url"] ?? i["external_url"]) as? String).flatMap(URL.init(string:))
            e.contentHTML = i["content_html"] as? String
            e.excerpt = (i["summary"] ?? i["content_text"]) as? String ?? ""
            e.imageURL = ((i["image"] ?? i["banner_image"]) as? String).flatMap(URL.init(string:))
            e.publishedAt = (i["date_published"] as? String).flatMap(DateParsing.parse) ?? .distantPast
            e.author = ((i["authors"] as? [[String: Any]])?.first?["name"] ?? (i["author"] as? [String: Any])?["name"]) as? String ?? ""
            if let a = (i["attachments"] as? [[String: Any]])?.first(where: { ($0["mime_type"] as? String)?.hasPrefix("audio") == true }) {
                e.audioURL = (a["url"] as? String).flatMap(URL.init(string:))
                e.durationSeconds = (a["duration_in_seconds"] as? NSNumber)?.intValue ?? 0
            }
            return finish(e, base: url)
        }
        return feed
    }

    private final class XMLDelegate: NSObject, XMLParserDelegate {
        let base: URL
        var feed = ParsedFeed()
        var sawFeed = false
        private var path: [String] = []
        private var text = ""
        private var entry: ParsedEntry?

        init(base: URL) { self.base = base }

        private func link(_ s: String?) -> URL? {
            guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return URL(string: s, relativeTo: base)?.absoluteURL
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            let name = name.lowercased()
            path.append(name)
            text = ""
            switch name {
            case "rss", "rdf:rdf", "feed": sawFeed = true
            case "item", "entry": entry = ParsedEntry()
            case "link":
                guard let href = link(a["href"]) else { break } // Atom style
                let rel = a["rel"] ?? "alternate"
                if entry != nil {
                    if rel == "alternate" { if entry?.url == nil { entry?.url = href } }
                    if rel == "enclosure", a["type"]?.hasPrefix("audio") == true { entry?.audioURL = href }
                } else if rel == "alternate" { feed.siteURL = feed.siteURL ?? href }
            case "enclosure":
                guard let u = link(a["url"]) else { break }
                let type = a["type"] ?? ""
                if type.hasPrefix("audio") || ["mp3", "m4a"].contains(u.pathExtension.lowercased()) { entry?.audioURL = u }
                if type.hasPrefix("image") { if entry?.imageURL == nil { entry?.imageURL = u } }
            case "media:thumbnail", "media:content":
                let isImage = name == "media:thumbnail" || a["medium"] == "image" || a["type"]?.hasPrefix("image") == true
                if isImage, let u = link(a["url"]) { if entry?.imageURL == nil { entry?.imageURL = u } }
            case "itunes:image":
                if let u = link(a["href"]) { if entry != nil { entry?.imageURL = u } else { feed.iconURL = u } }
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA data: Data) { text += String(decoding: data, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let name = name.lowercased()
            let parent = path.dropLast().last ?? ""
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            path.removeLast()
            defer { text = "" }

            if name == "item" || name == "entry" {
                if let e = entry { feed.entries.append(e) }
                entry = nil
                return
            }
            guard !value.isEmpty else { return }
            if entry != nil {
                let direct = parent == "item" || parent == "entry"
                switch name {
                case "title" where direct: entry?.title = value
                case "link" where direct: if entry?.url == nil { entry?.url = link(value) }
                case "guid", "id": if direct { entry?.guid = value }
                case "description" where direct, "summary" where direct, "itunes:summary" where direct:
                    if entry?.excerpt.isEmpty == true { entry?.excerpt = value }
                case "media:description": if entry?.excerpt.isEmpty == true { entry?.excerpt = value }
                case "content:encoded" where direct, "content" where direct: entry?.contentHTML = value
                case "dc:creator", "itunes:author": if entry?.author.isEmpty == true { entry?.author = value }
                case "author" where direct: if entry?.author.isEmpty == true { entry?.author = value }
                case "name" where parent == "author": entry?.author = value
                case "pubdate", "published", "dc:date": entry?.publishedAt = DateParsing.parse(value) ?? .distantPast
                case "updated": if entry?.publishedAt == .distantPast { entry?.publishedAt = DateParsing.parse(value) ?? .distantPast }
                case "yt:videoid": entry?.videoID = value
                case "itunes:duration": entry?.durationSeconds = DateParsing.clock(value)
                default: break
                }
            } else {
                switch (parent, name) {
                case ("channel", "title"), ("feed", "title"): feed.title = HTMLEntities.decode(value).collapsedWhitespace
                case ("channel", "description"), ("feed", "subtitle"): feed.detail = HTMLParser.parse(value).innerText.truncated(to: 280)
                case ("channel", "link"): feed.siteURL = feed.siteURL ?? link(value)
                case ("image", "url"): feed.iconURL = feed.iconURL ?? link(value)
                case ("feed", "icon"), ("feed", "logo"): feed.iconURL = feed.iconURL ?? link(value)
                default: break
                }
            }
        }
    }
}
