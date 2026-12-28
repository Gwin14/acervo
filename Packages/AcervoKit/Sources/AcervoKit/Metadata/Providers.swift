import Foundation

/// A source that knows a site better than its HTML does.
protocol MetadataProvider: Sendable {
    func matches(_ url: URL, host: String) -> Bool
    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata?
    /// When true the page itself does not need to be downloaded.
    var isComplete: Bool { get }
}

extension MetadataProvider {
    var isComplete: Bool { false }
}

enum Providers {
    static let all: [any MetadataProvider] = [
        AppleMediaProvider(), SpotifyProvider(), YouTubeProvider(), VimeoProvider(), SteamProvider(), GitHubProvider(),
        WikipediaProvider(), XProvider(), BlueskyProvider(), MastodonProvider(), RedditProvider(), TikTokProvider(),
        SoundCloudProvider(), AmazonProvider(), OpenLibraryProvider(),
    ]

    static func provider(for url: URL) -> (any MetadataProvider)? {
        let host = URLNormalizer.displayHost(url)
        return all.first { $0.matches(url, host: host) }
    }
}

// MARK: - oEmbed

struct OEmbed: Decodable, Sendable {
    var title: String?
    var author_name: String?
    var author_url: String?
    var provider_name: String?
    var thumbnail_url: String?
    var thumbnail_width: Double?
    var thumbnail_height: Double?
    var description: String?
    var duration: Int?
    var html: String?

    private enum CodingKeys: String, CodingKey {
        case title, author_name, author_url, provider_name, thumbnail_url, thumbnail_width, thumbnail_height, description, duration, html
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ k: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil }
        func number(_ k: CodingKeys) -> Double? { ((try? c.decodeIfPresent(Double.self, forKey: k)) ?? nil) ?? text(k).flatMap(Double.init) }
        title = text(.title); author_name = text(.author_name); author_url = text(.author_url)
        provider_name = text(.provider_name); thumbnail_url = text(.thumbnail_url)
        thumbnail_width = number(.thumbnail_width); thumbnail_height = number(.thumbnail_height)
        description = text(.description); duration = number(.duration).map { Int($0) }; html = text(.html)
    }

    static func fetch(_ endpoint: String, target: URL, http: HTTPClient) async throws -> OEmbed {
        var c = URLComponents(string: endpoint)!
        c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: "url", value: target.absoluteString)]
        return try await http.json(OEmbed.self, from: c.url!)
    }
}

// MARK: - Apple

struct ITunesResult: Decodable, Sendable {
    var wrapperType: String?
    var kind: String?
    var collectionType: String?
    var trackId: Int?
    var collectionId: Int?
    var trackName: String?
    var collectionName: String?
    var artistName: String?
    var artworkUrl100: String?
    var artworkUrl512: String?
    var artworkUrl600: String?
    var previewUrl: String?
    var episodeUrl: String?
    var feedUrl: String?
    var trackTimeMillis: Int?
    var primaryGenreName: String?
    var genres: [String]?
    var releaseDate: String?
    var trackCount: Int?
    var formattedPrice: String?
    var collectionPrice: Double?
    var currency: String?
    var description: String?
    var longDescription: String?
    var averageUserRating: Double?
    var sellerName: String?
    var trackViewUrl: String?
    var collectionViewUrl: String?

    enum CodingKeys: String, CodingKey {
        case wrapperType, kind, collectionType, trackId, collectionId, trackName, collectionName, artistName, artworkUrl100, artworkUrl512
        case artworkUrl600, previewUrl, episodeUrl, feedUrl, trackTimeMillis, primaryGenreName, genres, releaseDate, trackCount
        case formattedPrice, collectionPrice, currency, description, longDescription, averageUserRating, sellerName
        case trackViewUrl, collectionViewUrl
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil }
        func i(_ k: CodingKeys) -> Int? { (try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil }
        func d(_ k: CodingKeys) -> Double? { (try? c.decodeIfPresent(Double.self, forKey: k)) ?? nil }
        wrapperType = s(.wrapperType); kind = s(.kind); collectionType = s(.collectionType)
        trackId = i(.trackId); collectionId = i(.collectionId)
        trackName = s(.trackName); collectionName = s(.collectionName); artistName = s(.artistName)
        artworkUrl100 = s(.artworkUrl100); artworkUrl512 = s(.artworkUrl512); artworkUrl600 = s(.artworkUrl600)
        previewUrl = s(.previewUrl); episodeUrl = s(.episodeUrl); feedUrl = s(.feedUrl)
        trackTimeMillis = i(.trackTimeMillis); primaryGenreName = s(.primaryGenreName)
        // Podcasts send genres as objects, books and apps as plain strings.
        genres = (try? c.decodeIfPresent([String].self, forKey: .genres)) ?? nil
        releaseDate = s(.releaseDate); trackCount = i(.trackCount); formattedPrice = s(.formattedPrice)
        collectionPrice = d(.collectionPrice); currency = s(.currency)
        description = s(.description); longDescription = s(.longDescription)
        averageUserRating = d(.averageUserRating); sellerName = s(.sellerName)
        trackViewUrl = s(.trackViewUrl); collectionViewUrl = s(.collectionViewUrl)
    }

    var artwork: URL? {
        guard let base = artworkUrl600 ?? artworkUrl512 ?? artworkUrl100 else { return nil }
        let big = base.replacing(/\/\d+x\d+(bb|cc|sr)?(-\d+)?\./) { "/1200x1200\($0.output.1 ?? "bb")." }
        return URL(string: big)
    }

    var year: Int? { releaseDate.flatMap { Int($0.prefix(4)) } }
}

struct ITunesResponse: Decodable, Sendable { var results: [ITunesResult] }

public enum ITunes {
    static func lookup(id: String, country: String?, entity: String? = nil, http: HTTPClient) async throws -> [ITunesResult] {
        var c = URLComponents(string: "https://itunes.apple.com/lookup")!
        c.queryItems = [URLQueryItem(name: "id", value: id)]
        if let country { c.queryItems?.append(.init(name: "country", value: country)) }
        if let entity { c.queryItems?.append(.init(name: "entity", value: entity)) }
        return try await http.json(ITunesResponse.self, from: c.url!).results
    }

    static func search(_ term: String, entity: String, http: HTTPClient, limit: Int = 6, country: String? = nil) async throws -> [ITunesResult] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: term), .init(name: "entity", value: entity), .init(name: "limit", value: "\(limit)"),
                        .init(name: "country", value: country ?? Locale.current.region?.identifier ?? "US")]
        return try await http.json(ITunesResponse.self, from: c.url!).results
    }

    /// Public 30 second preview for a song found on another service.
    static func preview(title: String, artist: String, http: HTTPClient) async -> ITunesResult? {
        guard let results = try? await search("\(title) \(artist)", entity: "song", http: http) else { return nil }
        let t = simplified(title), a = artist.folded
        return results.first { r in
            guard r.previewUrl != nil, let name = r.trackName, let by = r.artistName?.folded else { return false }
            let sameTitle = simplified(name) == t || simplified(name).hasPrefix(t) || t.hasPrefix(simplified(name))
            return sameTitle && (a.isEmpty || a.contains(by) || by.contains(a.split(separator: ",").first.map(String.init) ?? a))
        }
    }

    private static func simplified(_ s: String) -> String {
        s.folded.replacing(/\s*[\(\[].*$/, with: "").replacing(/\s+-\s+.*$/, with: "").trimmingCharacters(in: .whitespaces)
    }
}

struct AppleMediaProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool {
        ["music.apple.com", "books.apple.com", "podcasts.apple.com", "apps.apple.com", "itunes.apple.com"].contains(host)
    }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        let parts = url.pathComponents.filter { $0 != "/" }
        let country = parts.first.flatMap { $0.count == 2 ? $0 : nil }
        let host = URLNormalizer.displayHost(url)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let trackID = query?.first { $0.name == "i" }?.value
        let lastID = parts.last.map { $0.hasPrefix("id") ? String($0.dropFirst(2)) : $0 }.flatMap { $0.allSatisfy(\.isNumber) ? $0 : nil }
        var out = LinkMetadata(url: url)

        if host == "podcasts.apple.com" {
            guard let lastID else { return nil }
            out.kind = .podcast
            if let trackID, let list = try? await ITunes.lookup(id: lastID, country: country, entity: "podcastEpisode", http: http),
               let ep = list.first(where: { $0.trackId.map(String.init) == trackID }) {
                fill(&out, ep)
                out.title = ep.trackName
                out.subtitle = ep.collectionName
                out.meta.audioURL = ep.episodeUrl
                out.meta.audioIsPreview = false
            } else if let show = try await ITunes.lookup(id: lastID, country: country, http: http).first {
                fill(&out, show)
                out.title = show.collectionName ?? show.trackName
                out.subtitle = show.artistName
                out.meta.durationSeconds = nil
                out.meta.year = nil
                if trackID != nil { out.title = nil } // the page knows the episode title
                out.meta.feedURLs = show.feedUrl.map { [$0] }
            }
            out.siteName = "Apple Podcasts"
            out.coverAspect = 1
            return out
        }

        guard let id = trackID ?? lastID, let r = try await ITunes.lookup(id: id, country: country, http: http).first else { return nil }
        fill(&out, r)
        switch host {
        case "books.apple.com":
            out.kind = .book
            out.siteName = "Apple Books"
            out.title = r.trackName ?? r.collectionName
            out.meta.price = r.formattedPrice
        case "apps.apple.com":
            let isGame = r.primaryGenreName == "Games" || r.genres?.contains("Games") == true || r.genres?.contains("Jogos") == true
            out.kind = isGame ? .game : .product
            out.siteName = "App Store"
            out.title = r.trackName
            out.subtitle = r.sellerName ?? r.artistName
            out.coverAspect = 1
            out.meta.price = r.formattedPrice
            out.meta.platform = "iOS"
        default:
            out.kind = .music
            out.siteName = "Apple Music"
            out.title = r.trackName ?? r.collectionName
            out.coverAspect = 1
            if out.meta.audioURL == nil,
               let song = try? await ITunes.lookup(id: id, country: country, entity: "song", http: http).first(where: { $0.previewUrl != nil }) {
                out.meta.audioURL = song.previewUrl
                out.meta.audioIsPreview = true
            }
        }
        return out
    }

    private func fill(_ out: inout LinkMetadata, _ r: ITunesResult) {
        out.subtitle = r.artistName
        out.coverURL = r.artwork
        out.excerpt = (r.description ?? r.longDescription).map { HTMLParser.parse($0).innerText.truncated(to: 600) }
        out.meta.year = r.year
        out.meta.genres = (r.primaryGenreName.map { [$0] }) ?? r.genres.map { Array($0.prefix(3)) }
        out.meta.durationSeconds = r.trackTimeMillis.map { $0 / 1000 }
        out.meta.trackCount = r.trackCount
        out.meta.audioURL = r.previewUrl
        out.meta.audioIsPreview = r.previewUrl != nil
        if let v = r.averageUserRating { out.meta.rating = v; out.meta.ratingScale = 5 }
    }
}

// MARK: - Music

struct SpotifyProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host == "open.spotify.com" }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        var out = LinkMetadata(url: url)
        let path = url.path()
        let isPodcast = path.contains("/episode/") || path.contains("/show/")
        out.kind = isPodcast ? .podcast : .music
        out.siteName = "Spotify"
        out.coverAspect = 1

        let parts = url.pathComponents
        if let i = parts.firstIndex(where: { ["track", "album", "playlist", "artist", "episode", "show"].contains($0) }), i + 1 < parts.count {
            out.meta.embed = "spotify:\(parts[i]):\(parts[i + 1])"
        }

        async let embed = try? OEmbed.fetch("https://open.spotify.com/oembed", target: url, http: http)
        let reference = out.meta.embed
        async let entity = Self.entity(reference, http: http)
        if let e = await embed {
            out.title = e.title
            out.coverURL = e.thumbnail_url.flatMap { URL(string: Self.enlarged($0)) }
        }
        // The embed page carries the artist, date and preview as JSON.
        if let e = await entity {
            out.title = out.title ?? (e["title"] as? String ?? e["name"] as? String)
            out.subtitle = (e["subtitle"] as? String)?.nilIfBlank ?? (e["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ").nilIfBlank
            out.meta.year = ((e["releaseDate"] as? [String: Any])?["isoString"] as? String).flatMap { Int($0.prefix(4)) }
            out.meta.durationSeconds = (e["duration"] as? NSNumber).map { $0.intValue / 1000 }.flatMap { $0 > 0 ? $0 : nil }
            let tracks = e["trackList"] as? [[String: Any]] ?? []
            if !tracks.isEmpty { out.meta.trackCount = tracks.count }
            let preview = (e["audioPreview"] as? [String: Any])?["url"] as? String
                ?? tracks.lazy.compactMap { ($0["audioPreview"] as? [String: Any])?["url"] as? String }.first
            if let preview { out.meta.audioURL = preview; out.meta.audioIsPreview = true }
        }
        if path.contains("/track/"), let title = out.title, let match = await ITunes.preview(title: title, artist: out.subtitle ?? "", http: http) {
            out.subtitle = out.subtitle ?? match.artistName
            out.meta.audioURL = match.previewUrl
            out.meta.audioIsPreview = true
            out.meta.genres = match.primaryGenreName.map { [$0] }
            out.meta.year = out.meta.year ?? match.year
            out.meta.durationSeconds = out.meta.durationSeconds ?? match.trackTimeMillis.map { $0 / 1000 }
        }
        return out
    }

    var isComplete: Bool { true }

    private static func entity(_ embed: String?, http: HTTPClient) async -> [String: Any]? {
        guard let parts = embed?.split(separator: ":"), parts.count == 3,
              let r = try? await http.get(URL(string: "https://open.spotify.com/embed/\(parts[1])/\(parts[2])")!), r.status == 200,
              let script = HTMLParser.parse(r.html).first(where: { $0["id"] == "__NEXT_DATA__" }),
              let json = try? JSONSerialization.jsonObject(with: Data(script.textContentRaw.utf8)) as? [String: Any],
              let props = (json["props"] as? [String: Any])?["pageProps"] as? [String: Any],
              let data = (props["state"] as? [String: Any])?["data"] as? [String: Any] else { return nil }
        return data["entity"] as? [String: Any]
    }

    /// Album art ships in fixed sizes encoded in the file name.
    static func enlarged(_ address: String) -> String {
        address.replacingOccurrences(of: "ab67616d00001e02", with: "ab67616d0000b273")
            .replacingOccurrences(of: "image-cdn-ak.spotifycdn.com", with: "i.scdn.co")
            .replacingOccurrences(of: "image-cdn-fa.spotifycdn.com", with: "i.scdn.co")
    }
}

struct SoundCloudProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host == "soundcloud.com" }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        let e = try await OEmbed.fetch("https://soundcloud.com/oembed?format=json", target: url, http: http)
        var out = LinkMetadata(url: url)
        out.kind = .music
        out.siteName = "SoundCloud"
        out.title = e.author_name.flatMap { by in e.title?.replacingOccurrences(of: " by \(by)", with: "") } ?? e.title
        out.subtitle = e.author_name
        out.excerpt = e.description?.nilIfBlank
        out.coverURL = e.thumbnail_url.flatMap(URL.init(string:))
        out.coverAspect = 1
        out.meta.embed = "soundcloud:" + url.absoluteString
        return out
    }
}

// MARK: - Video

public enum YouTube {
    public static func videoID(in url: URL) -> String? {
        let host = URLNormalizer.displayHost(url)
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "youtu.be" { return parts.first }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" else { return nil }
        if parts.first == "watch" {
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
        }
        if parts.count >= 2, ["shorts", "live", "embed", "v"].contains(parts[0]) { return parts[1] }
        return nil
    }

    /// The page keeps the whole text, line breaks included, next to the player data.
    static func fullDescription(in html: String) -> String? {
        guard let start = html.range(of: "\"shortDescription\":\"") else { return nil }
        var end = start.upperBound, escaped = false
        while end < html.endIndex {
            let c = html[end]
            if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { break }
            end = html.index(after: end)
        }
        guard end < html.endIndex, let text = try? JSONDecoder().decode(String.self, from: Data("\"\(html[start.upperBound..<end])\"".utf8)) else { return nil }
        return text.nilIfBlank
    }

    public static func thumbnail(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg")! }
    public static func fallbackThumbnail(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")! }

    /// Stills YouTube takes along the video, used by the film strip.
    public static func stills(_ id: String) -> [URL] {
        (1...3).map { URL(string: "https://i.ytimg.com/vi/\(id)/hq\($0).jpg")! }
    }
}

struct YouTubeProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { YouTube.videoID(in: url) != nil }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let id = YouTube.videoID(in: url) else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .video
        out.siteName = "YouTube"
        out.coverURL = YouTube.thumbnail(id)
        out.coverAspect = 16.0 / 9
        out.meta.embed = "youtube:\(id)"
        out.iconURL = URL(string: "https://www.youtube.com/s/desktop/icons/apple-touch-icon.png")
        let watch = URL(string: "https://www.youtube.com/watch?v=\(id)")!
        if let e = try? await OEmbed.fetch("https://www.youtube.com/oembed?format=json", target: watch, http: http) {
            out.title = e.title
            out.subtitle = e.author_name
        }
        return out
    }
}

struct VimeoProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host == "vimeo.com" }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        let e = try await OEmbed.fetch("https://vimeo.com/api/oembed.json", target: url, http: http)
        var out = LinkMetadata(url: url)
        out.kind = .video
        out.siteName = "Vimeo"
        out.title = e.title
        out.subtitle = e.author_name
        out.excerpt = e.description?.nilIfBlank
        out.meta.durationSeconds = e.duration
        out.coverURL = e.thumbnail_url.flatMap { URL(string: $0.replacing(/_\d+x\d+/, with: "_1280")) }
        if let w = e.thumbnail_width, let h = e.thumbnail_height, h > 0 { out.coverAspect = w / h }
        if let id = url.pathComponents.last(where: { $0.allSatisfy(\.isNumber) && !$0.isEmpty }) { out.meta.embed = "vimeo:\(id)" }
        return out
    }
}

// MARK: - Games

struct SteamProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host == "store.steampowered.com" && url.path().contains("/app/") }
    var isComplete: Bool { true }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let id = url.path().firstMatch(of: /\/app\/(\d+)/)?.1 else { return nil }
        let lang = Locale.preferredLanguages.first?.hasPrefix("pt") == true ? "brazilian" : "english"
        let cc = Locale.current.region?.identifier.lowercased() ?? "us"
        let json = try await http.jsonObject(from: URL(string: "https://store.steampowered.com/api/appdetails?appids=\(id)&l=\(lang)&cc=\(cc)")!)
        guard let entry = (json as? [String: Any])?[String(id)] as? [String: Any], let d = entry["data"] as? [String: Any] else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .game
        out.siteName = "Steam"
        out.title = d["name"] as? String
        out.subtitle = (d["developers"] as? [String])?.first
        out.excerpt = (d["short_description"] as? String).map(HTMLEntities.decode)
        out.coverURL = URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/library_600x900_2x.jpg")
        out.coverAspect = 2.0 / 3
        out.iconURL = URL(string: "https://store.steampowered.com/favicon.ico")
        out.meta.genres = (d["genres"] as? [[String: Any]])?.compactMap { $0["description"] as? String }.prefix(3).map { $0 }
        out.meta.publisher = (d["publishers"] as? [String])?.first
        out.meta.platform = (d["platforms"] as? [String: Bool]).map { p in
            [("windows", "Windows"), ("mac", "Mac"), ("linux", "Linux")].filter { p[$0.0] == true }.map(\.1).joined(separator: ", ")
        }
        if d["is_free"] as? Bool == true { out.meta.price = String(localized: "Grátis") }
        else { out.meta.price = (d["price_overview"] as? [String: Any])?["final_formatted"] as? String }
        if let score = (d["metacritic"] as? [String: Any])?["score"] as? NSNumber { out.meta.rating = score.doubleValue; out.meta.ratingScale = 100 }
        if let date = (d["release_date"] as? [String: Any])?["date"] as? String, let y = date.firstMatch(of: /\d{4}/) { out.meta.year = Int(y.0) }
        if let header = d["header_image"] as? String { out.meta.openGraph = ["og:image": header, "og:title": out.title ?? "", "og:description": out.excerpt ?? ""] }
        return out
    }
}

// MARK: - Code

struct GitHubProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool {
        host == "github.com" && url.pathComponents.count >= 3 && !["features", "blog", "topics", "sponsors", "orgs", "marketplace"].contains(url.pathComponents[1])
    }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        struct Repo: Decodable { var full_name: String; var description: String?; var stargazers_count: Int; var forks_count: Int; var language: String?; var topics: [String]?; var owner: Owner; var pushed_at: String?
            struct Owner: Decodable { var avatar_url: String; var login: String } }
        let p = url.pathComponents
        let repo = try await http.json(Repo.self, from: URL(string: "https://api.github.com/repos/\(p[1])/\(p[2])")!)
        var out = LinkMetadata(url: url)
        out.kind = .code
        out.siteName = "GitHub"
        // Issues, pull requests and files keep the title of their own page.
        if p.count <= 3 || p[3] == "tree" { out.title = repo.full_name }
        out.subtitle = repo.owner.login
        out.excerpt = repo.description
        out.meta.stars = repo.stargazers_count
        out.meta.forks = repo.forks_count
        out.meta.programmingLanguage = repo.language
        out.meta.avatarURL = repo.owner.avatar_url
        out.tags = Array((repo.topics ?? []).prefix(4)).map { $0.replacingOccurrences(of: "-", with: " ") }
        out.iconURL = URL(string: "https://github.githubassets.com/favicons/favicon.png")
        if p.count <= 3 {
            let r = try? await http.get(URL(string: "https://api.github.com/repos/\(p[1])/\(p[2])/readme")!, accept: "application/vnd.github.html")
            if let r, r.status == 200 {
                let base = URL(string: "https://raw.githubusercontent.com/\(p[1])/\(p[2])/HEAD/")!
                out.article = ReaderExtractor.document(from: HTMLParser.parse(r.html), url: base, title: repo.full_name)
            }
        }
        return out
    }
}

// MARK: - Reading

struct WikipediaProvider: MetadataProvider {
    var isComplete: Bool { true }
    func matches(_ url: URL, host: String) -> Bool { host.hasSuffix("wikipedia.org") && url.path().contains("/wiki/") }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let slug = url.path().components(separatedBy: "/wiki/").last?.nilIfBlank else { return nil }
        let lang = URLNormalizer.displayHost(url).split(separator: ".").first.map(String.init) ?? "pt"
        let base = "https://\(lang).wikipedia.org/api/rest_v1/page"
        let encoded = slug.replacingOccurrences(of: "/", with: "%2F")
        async let summary = http.jsonObject(from: URL(string: "\(base)/summary/\(encoded)")!)
        async let html = try? http.get(URL(string: "\(base)/html/\(encoded)")!)

        var out = LinkMetadata(url: url)
        out.kind = .article
        out.siteName = "Wikipédia"
        out.iconURL = URL(string: "https://www.wikipedia.org/static/apple-touch/wikipedia.png")
        if let s = try await summary as? [String: Any] {
            out.title = s["title"] as? String
            out.subtitle = (s["description"] as? String).map { $0.prefix(1).uppercased() + $0.dropFirst() }
            out.excerpt = s["extract"] as? String
            let image = (s["originalimage"] as? [String: Any]) ?? (s["thumbnail"] as? [String: Any])
            // The original can be a 40 MB scan; the thumbnail service scales it.
            if let t = (s["thumbnail"] as? [String: Any])?["source"] as? String { out.coverURL = URL(string: t.replacing(/\/\d+px-/, with: "/960px-")) }
            if let w = image?["width"] as? Double, let h = image?["height"] as? Double, h > 0 { out.coverAspect = w / h }
        }
        if let r = await html, r.status == 200 {
            out.article = ReaderExtractor.document(from: HTMLParser.parse(r.html), url: url, title: out.title)
            out.article?.siteName = "Wikipédia"
            out.article?.byline = nil
            out.meta.readingMinutes = out.article?.readingMinutes
        }
        return out
    }
}

// MARK: - Social

struct XProvider: MetadataProvider {
    var isComplete: Bool { true }
    func matches(_ url: URL, host: String) -> Bool { (host == "x.com" || host == "twitter.com") && url.path().contains("/status/") }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        var target = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        target.host = "twitter.com"
        let e = try await OEmbed.fetch("https://publish.twitter.com/oembed?omit_script=1&dnt=1", target: target.url!, http: http)
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = "X"
        out.subtitle = e.author_name
        out.meta.network = "X"
        out.meta.handle = (e.author_url.flatMap(URL.init(string:)) ?? url).pathComponents.dropFirst().first.map { "@\($0)" }
        if let html = e.html {
            let root = HTMLParser.parse(html.replacing(/<br\s*\/?>/, with: "\n"))
            if let p = root.first("p") {
                out.body = p.textContent.replacing(/\s*pic\.(twitter|x)\.com\/\w+/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let date = root.all("a").last?.innerText { out.meta.publishedAt = DateParsing.parse(date) }
        }
        out.title = out.body?.collapsedWhitespace.truncated(to: 90)
        return out
    }
}

struct BlueskyProvider: MetadataProvider {
    var isComplete: Bool { true }
    func matches(_ url: URL, host: String) -> Bool { host == "bsky.app" && url.path().contains("/post/") }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        let p = url.pathComponents
        guard p.count >= 5 else { return nil }
        let uri = "at://\(p[2])/app.bsky.feed.post/\(p[4])"
        var c = URLComponents(string: "https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread")!
        c.queryItems = [.init(name: "uri", value: uri), .init(name: "depth", value: "0"), .init(name: "parentHeight", value: "0")]
        guard let json = try await http.jsonObject(from: c.url!) as? [String: Any],
              let post = (json["thread"] as? [String: Any])?["post"] as? [String: Any],
              let author = post["author"] as? [String: Any], let record = post["record"] as? [String: Any] else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = "Bluesky"
        out.meta.network = "Bluesky"
        out.body = record["text"] as? String
        out.title = out.body?.collapsedWhitespace.truncated(to: 90)
        out.subtitle = (author["displayName"] as? String)?.nilIfBlank ?? author["handle"] as? String
        out.meta.handle = (author["handle"] as? String).map { "@\($0)" }
        out.meta.avatarURL = author["avatar"] as? String
        out.meta.publishedAt = (record["createdAt"] as? String).flatMap(DateParsing.parse)
        if let embed = post["embed"] as? [String: Any] {
            if let image = (embed["images"] as? [[String: Any]])?.first {
                out.coverURL = (image["fullsize"] as? String).flatMap(URL.init(string:))
                if let r = image["aspectRatio"] as? [String: Double], let w = r["width"], let h = r["height"], h > 0 { out.coverAspect = w / h }
            } else if let ext = embed["external"] as? [String: Any] {
                out.coverURL = (ext["thumb"] as? String).flatMap(URL.init(string:))
            } else if let thumb = embed["thumbnail"] as? String {
                out.coverURL = URL(string: thumb)
            }
        }
        return out
    }
}

struct MastodonProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { url.path().firstMatch(of: /^\/@[^\/]+\/\d{10,}$/) != nil }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let host = url.host(), let id = url.pathComponents.last,
              let j = try await http.jsonObject(from: URL(string: "https://\(host)/api/v1/statuses/\(id)")!) as? [String: Any],
              let account = j["account"] as? [String: Any] else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = "Mastodon"
        out.meta.network = "Mastodon"
        out.body = (j["content"] as? String).map { HTMLParser.parse($0.replacing(/<br\s*\/?>/, with: "\n").replacingOccurrences(of: "</p><p>", with: "\n\n")).textContent }
        out.title = out.body?.collapsedWhitespace.truncated(to: 90)
        out.subtitle = (account["display_name"] as? String)?.nilIfBlank ?? account["username"] as? String
        out.meta.handle = (account["acct"] as? String).map { "@\($0)" }
        out.meta.avatarURL = account["avatar_static"] as? String
        out.meta.publishedAt = (j["created_at"] as? String).flatMap(DateParsing.parse)
        if let media = (j["media_attachments"] as? [[String: Any]])?.first { out.coverURL = (media["preview_url"] as? String).flatMap(URL.init(string:)) }
        return out
    }
}

struct RedditProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host.hasSuffix("reddit.com") && url.path().contains("/comments/") }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = "Reddit"
        out.meta.network = "Reddit"
        out.iconURL = URL(string: "https://www.redditstatic.com/shreddit/assets/favicon/192x192.png")
        let p = url.pathComponents
        if let r = p.firstIndex(of: "r"), r + 1 < p.count { out.meta.handle = "r/\(p[r + 1])" }

        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        c.query = nil
        c.path = c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        c.path = "/" + c.path + ".json"
        if let list = try? await http.jsonObject(from: c.url!) as? [[String: Any]],
           let post = (((list.first?["data"] as? [String: Any])?["children"] as? [[String: Any]])?.first)?["data"] as? [String: Any] {
            out.title = (post["title"] as? String).map(HTMLEntities.decode)
            out.body = [out.title, (post["selftext"] as? String).map(HTMLEntities.decode)?.nilIfBlank].compactMap(\.self).joined(separator: "\n\n")
            out.subtitle = (post["author"] as? String).map { "u/\($0)" }
            if let t = post["created_utc"] as? Double { out.meta.publishedAt = Date(timeIntervalSince1970: t) }
            if let source = (((post["preview"] as? [String: Any])?["images"] as? [[String: Any]])?.first?["source"] as? [String: Any]) {
                out.coverURL = (source["url"] as? String).flatMap { URL(string: HTMLEntities.decode($0)) }
                if let w = source["width"] as? Double, let h = source["height"] as? Double, h > 0 { out.coverAspect = w / h }
            }
            return out
        }
        if let e = try? await OEmbed.fetch("https://www.reddit.com/oembed", target: url, http: http) {
            out.title = e.title
            out.body = e.title
            out.subtitle = e.author_name.map { "u/\($0)" }
        }
        return out
    }
}

struct TikTokProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host.hasSuffix("tiktok.com") }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        let e = try await OEmbed.fetch("https://www.tiktok.com/oembed", target: url, http: http)
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = "TikTok"
        out.meta.network = "TikTok"
        out.title = e.title?.nilIfBlank ?? e.author_name
        out.body = e.title
        out.subtitle = e.author_name
        out.meta.handle = e.author_url?.split(separator: "/").last.map(String.init)
        out.coverURL = e.thumbnail_url.flatMap(URL.init(string:))
        if let w = e.thumbnail_width, let h = e.thumbnail_height, h > 0 { out.coverAspect = w / h }
        return out
    }
}

// MARK: - Shopping and books

struct AmazonProvider: MetadataProvider {
    func matches(_ url: URL, host: String) -> Bool { host.contains("amazon.") && URLNormalizer.asin(in: url) != nil }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let asin = URLNormalizer.asin(in: url) else { return nil }
        var out = LinkMetadata(url: url)
        out.siteName = "Amazon"
        out.iconURL = URL(string: "https://www.amazon.com/favicon.ico")

        if let r = try? await http.get(url), r.status == 200 {
            let root = HTMLParser.parse(r.html)
            let isWall = root.first { $0.tag == "form" && ($0["action"] ?? "").contains("validateCaptcha") } != nil
            if !isWall {
                func byID(_ id: String) -> HTMLNode? { root.first { $0["id"] == id } }
                out.title = (byID("productTitle") ?? byID("ebooksProductTitle"))?.innerText.nilIfBlank
                out.subtitle = (root.first { $0.hasClass("author") }?.first("a") ?? byID("bylineInfo"))?.innerText.nilIfBlank
                out.meta.price = root.first { $0.hasClass("a-price") }?.first { $0.hasClass("a-offscreen") }?.innerText.nilIfBlank
                if let img = byID("landingImage") ?? byID("imgBlkFront") ?? byID("ebooksImgBlkFront") {
                    out.coverURL = (img["data-old-hires"]?.nilIfBlank ?? img["src"]).flatMap { PageMetadataExtractor.absolute($0, base: url) }
                }
                if let stars = root.first(where: { $0.hasClass("a-icon-alt") })?.innerText.firstMatch(of: /^(\d[.,]\d)/) {
                    out.meta.rating = Double(stars.1.replacingOccurrences(of: ",", with: "."))
                    out.meta.ratingScale = 5
                }
                let crumbs = byID("wayfinding-breadcrumbs_feature_div")?.innerText.folded ?? ""
                if crumbs.contains("livros") || crumbs.contains("books") || crumbs.contains("kindle") || byID("rpi-attribute-book_details-isbn13") != nil { out.kind = .book }
                out.excerpt = (byID("bookDescription_feature_div") ?? byID("productDescription"))?.innerText.nilIfBlank?.truncated(to: 600)
            }
        }
        // Printed books use their ISBN-10 as ASIN, which opens the public catalogs.
        if asin.first?.isNumber == true {
            out.kind = .book
            out.meta.isbn = asin
            if out.title == nil || out.coverURL == nil, let book = await BookCatalog.lookup(isbn: asin, http: http) { out.fill(from: book) }
        }
        if out.coverURL == nil { out.coverURL = URL(string: "https://m.media-amazon.com/images/P/\(asin).01._SCLZZZZZZZ_SX500_.jpg") }
        out.kind = out.kind ?? .product
        return out
    }
}

/// The site asks browsers to prove they are human, the public catalog does not.
struct OpenLibraryProvider: MetadataProvider {
    var isComplete: Bool { true }
    func matches(_ url: URL, host: String) -> Bool { host == "openlibrary.org" && url.path().contains(/\/(works|books)\/OL\d+[WM]/) }

    func fetch(_ url: URL, http: HTTPClient) async throws -> LinkMetadata? {
        guard let m = url.path().firstMatch(of: /\/(works|books)\/(OL\d+[WM])/),
              let api = URL(string: "https://openlibrary.org/\(m.1)/\(m.2).json"),
              let json = try await http.jsonObject(from: api) as? [String: Any] else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .book
        out.siteName = "Open Library"
        out.title = json["title"] as? String
        let text = json["description"]
        out.excerpt = (text as? String) ?? (text as? [String: Any])?["value"] as? String
        out.meta.pageCount = json["number_of_pages"] as? Int
        out.meta.publisher = (json["publishers"] as? [String])?.first
        if let cover = (json["covers"] as? [Int])?.first(where: { $0 > 0 }) { out.coverURL = URL(string: "https://covers.openlibrary.org/b/id/\(cover)-L.jpg") }
        let first = (json["authors"] as? [[String: Any]])?.first
        if let key = (first?["key"] as? String) ?? (first?["author"] as? [String: Any])?["key"] as? String, let a = URL(string: "https://openlibrary.org\(key).json"),
           let author = try? await http.jsonObject(from: a) as? [String: Any] { out.subtitle = author["name"] as? String }
        return out
    }
}

enum BookCatalog {
    static func lookup(isbn: String, http: HTTPClient) async -> LinkMetadata? {
        let clean = isbn.filter { $0.isNumber || $0 == "X" }
        guard clean.count >= 10, let url = URL(string: "https://openlibrary.org/api/books?bibkeys=ISBN:\(clean)&format=json&jscmd=data"),
              let json = try? await http.jsonObject(from: url) as? [String: Any], let b = json["ISBN:\(clean)"] as? [String: Any] else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .book
        out.title = b["title"] as? String
        out.subtitle = (b["authors"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.prefix(2).joined(separator: ", ").nilIfBlank
        out.meta.pageCount = b["number_of_pages"] as? Int
        out.meta.publisher = (b["publishers"] as? [[String: Any]])?.first?["name"] as? String
        out.meta.year = (b["publish_date"] as? String)?.firstMatch(of: /\d{4}/).flatMap { Int($0.0) }
        out.coverURL = ((b["cover"] as? [String: Any])?["large"] as? String).flatMap(URL.init(string:))
        return out
    }
}
