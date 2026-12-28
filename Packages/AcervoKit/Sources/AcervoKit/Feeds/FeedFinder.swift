import Foundation

public struct DiscoveredFeed: Sendable, Identifiable, Hashable {
    public var id: URL { url }
    public var url: URL
    public var title: String
    public var detail: String
    public var iconURL: URL?
    public var siteURL: URL?
    public var kind: FeedKind
    public var entryCount: Int
    public var latest: [String]
}

/// Turns whatever the person typed into something that can be followed:
/// a feed, a site, a YouTube channel, a subreddit or a podcast page.
public struct FeedFinder: Sendable {
    let http: HTTPClient
    public init(http: HTTPClient = .shared) { self.http = http }

    public func find(_ input: String) async throws -> [DiscoveredFeed] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let url: URL
        if text.hasPrefix("@"), !text.contains(where: \.isWhitespace) {
            url = URL(string: "https://www.youtube.com/\(text)")!
        } else if let u = URLNormalizer.firstURL(in: text) {
            url = u
        } else {
            return try await searchPodcasts(text)
        }
        return try await find(url)
    }

    public func find(_ url: URL) async throws -> [DiscoveredFeed] {
        for candidate in Self.knownFeeds(for: url) {
            if let hit = try? await load(candidate) { return [hit] }
        }
        let r = try await http.get(url)
        if let parsed = try? FeedParser.parse(r.data, url: r.url) { return [Self.describe(parsed, url: r.url)] }

        let host = URLNormalizer.displayHost(url)
        if host == "podcasts.apple.com" {
            if let m = try? await AppleMediaProvider().fetch(url, http: http), let f = m.meta.feedURLs?.first.flatMap(URL.init(string:)), let hit = try? await load(f) { return [hit] }
        }
        let html = r.html
        if host.hasSuffix("youtube.com"), let id = Self.channelID(in: html),
           let hit = try? await load(URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(id)")!) {
            var hit = hit
            hit.iconURL = PageMetadataExtractor.extract(from: HTMLParser.parse(html), url: url).coverURL
            return [hit]
        }

        let root = HTMLParser.parse(html)
        var candidates = PageMetadataExtractor.feeds(in: root, base: r.url)
        if candidates.isEmpty {
            candidates = ["/feed", "/rss", "/feed.xml", "/rss.xml", "/atom.xml", "/index.xml", "/feed.json"].compactMap { URL(string: $0, relativeTo: r.url)?.absoluteURL }
        }
        let icon = PageMetadataExtractor.icon(in: root, base: r.url)
        var found: [DiscoveredFeed] = []
        await withTaskGroup(of: (Int, DiscoveredFeed?).self) { group in
            for (i, c) in candidates.prefix(7).enumerated() { group.addTask { (i, try? await load(c)) } }
            var ordered: [(Int, DiscoveredFeed)] = []
            for await (i, hit) in group { if let hit { ordered.append((i, hit)) } }
            found = ordered.sorted { $0.0 < $1.0 }.map(\.1)
        }
        guard !found.isEmpty else { throw FeedError.notFound }
        var seen = Set<String>()
        return found.filter { seen.insert($0.title + $0.latest.joined()).inserted }.map { f in
            var f = f
            f.iconURL = f.iconURL ?? icon
            return f
        }
    }

    public func load(_ url: URL) async throws -> DiscoveredFeed { Self.describe(try await read(url), url: url) }

    public func read(_ url: URL) async throws -> ParsedFeed {
        let r = try await http.get(url, accept: "application/rss+xml, application/atom+xml, application/feed+json, application/xml;q=0.9, */*;q=0.5")
        guard r.status == 200 else { throw HTTPError.status(r.status) }
        return try FeedParser.parse(r.data, url: r.url)
    }

    private func searchPodcasts(_ term: String) async throws -> [DiscoveredFeed] {
        let results = try await ITunes.search(term, entity: "podcast", http: http, limit: 8)
        let found = results.compactMap { r -> DiscoveredFeed? in
            guard let u = r.feedUrl.flatMap(URL.init(string:)) else { return nil }
            return DiscoveredFeed(url: u, title: r.collectionName ?? r.trackName ?? "", detail: r.artistName ?? "", iconURL: r.artwork,
                                  siteURL: nil, kind: .podcast, entryCount: r.trackCount ?? 0, latest: [])
        }
        guard !found.isEmpty else { throw FeedError.notFound }
        return found
    }

    public static func describe(_ p: ParsedFeed, url: URL) -> DiscoveredFeed {
        DiscoveredFeed(url: url, title: p.title, detail: p.detail, iconURL: p.iconURL, siteURL: p.siteURL, kind: p.kind,
                       entryCount: p.entries.count, latest: p.entries.prefix(3).map(\.title))
    }

    static func knownFeeds(for url: URL) -> [URL] {
        let host = URLNormalizer.displayHost(url), parts = url.pathComponents.filter { $0 != "/" }
        var out: [String] = []
        if host.hasSuffix("youtube.com"), parts.count >= 2, parts[0] == "channel" { out.append("https://www.youtube.com/feeds/videos.xml?channel_id=\(parts[1])") }
        if host.hasSuffix("youtube.com"), parts.first == "playlist",
           let list = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "list" })?.value {
            out.append("https://www.youtube.com/feeds/videos.xml?playlist_id=\(list)")
        }
        if host.hasSuffix("reddit.com"), parts.first == "r", parts.count >= 2 { out.append("https://www.reddit.com/r/\(parts[1])/.rss") }
        if host == "github.com", parts.count == 2 { out.append("https://github.com/\(parts[0])/\(parts[1])/releases.atom") }
        if host.hasSuffix("substack.com") { out.append("https://\(host)/feed") }
        if host == "medium.com", let user = parts.first { out.append("https://medium.com/feed/\(user)") }
        if host == "bsky.app", parts.count >= 2, parts[0] == "profile" { out.append("https://bsky.app/profile/\(parts[1])/rss") }
        if parts.count == 1, parts[0].hasPrefix("@"), !host.hasSuffix("youtube.com"), !host.hasSuffix("tiktok.com") { out.append("https://\(host)/\(parts[0]).rss") }
        return out.compactMap(URL.init(string:))
    }

    static func channelID(in html: String) -> String? {
        for pattern in [#/feeds\/videos\.xml\?channel_id=(UC[\w-]{22})/#, #/"externalId":"(UC[\w-]{22})"/#, #/"channelId":"(UC[\w-]{22})"/#] {
            if let m = html.firstMatch(of: pattern) { return String(m.1) }
        }
        return nil
    }
}
