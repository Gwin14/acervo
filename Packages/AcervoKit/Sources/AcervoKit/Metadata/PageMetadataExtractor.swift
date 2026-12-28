import Foundation

/// Reads Open Graph, Twitter Cards, JSON-LD and plain HTML tags.
public enum PageMetadataExtractor {
    public static func extract(from root: HTMLNode, url: URL) -> LinkMetadata {
        var out = LinkMetadata(url: url)
        var tags: [String: String] = [:]
        for node in root.all("meta") {
            let key = (node["property"] ?? node["name"] ?? node["itemprop"])?.lowercased()
            guard let key, let content = node["content"]?.nilIfBlank, tags[key] == nil else { continue }
            tags[key] = content
        }
        func tag(_ names: String...) -> String? {
            for n in names { if let v = tags[n]?.collapsedWhitespace.nilIfBlank { return v } }
            return nil
        }
        func link(_ names: String...) -> URL? {
            for n in names { if let v = tags[n], let u = absolute(v, base: url) { return u } }
            return nil
        }

        let ld = JSONLD.nodes(in: root)

        out.title = tag("og:title", "twitter:title") ?? ld.lazy.compactMap { $0.string("headline") ?? $0.string("name") }.first
            ?? root.first("title")?.innerText.nilIfBlank ?? root.first("h1")?.innerText.nilIfBlank
        out.excerpt = tag("og:description", "twitter:description", "description")
        out.siteName = tag("og:site_name", "application-name", "al:ios:app_name")
        out.coverURL = link("og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src", "image", "thumbnail")
        if out.coverURL == nil, let href = root.first(where: { $0.tag == "link" && $0["rel"] == "image_src" })?["href"] {
            out.coverURL = absolute(href, base: url)
        }
        if let w = tag("og:image:width").flatMap(Double.init), let h = tag("og:image:height").flatMap(Double.init), w > 0, h > 0 {
            out.coverAspect = w / h
        }
        out.iconURL = icon(in: root, base: url)
        out.meta.themeColor = tag("theme-color").flatMap { HexColor($0)?.hex }
        out.meta.publishedAt = tag("article:published_time", "datepublished", "date", "og:article:published_time").flatMap(DateParsing.parse)
        out.subtitle = tag("author", "article:author", "twitter:creator", "book:author", "music:musician_description").flatMap { $0.hasPrefix("http") ? nil : $0 }
        if let d = tag("video:duration", "og:video:duration", "music:duration").flatMap(Int.init), d > 0 { out.meta.durationSeconds = d }
        else if let d = tag("duration").flatMap(DateParsing.isoDuration) { out.meta.durationSeconds = d }
        if let amount = tag("product:price:amount", "og:price:amount") {
            out.meta.price = PriceFormatting.format(amount: amount, currency: tag("product:price:currency", "og:price:currency"))
        }
        out.meta.isbn = tag("book:isbn", "books:isbn")
        // Site wide keyword stuffing is noise; short lists on articles are written by editors.
        if tags["og:type"] == "article", let keywords = tag("news_keywords", "keywords") {
            let list = keywords.split(separator: ",").map { String($0).asTag }.filter { $0.count > 2 && $0.count < 28 }
            if list.count <= 6 { out.tags = Array(list.prefix(4)) }
        }
        out.meta.feedURLs = feeds(in: root, base: url).map(\.absoluteString).nilIfEmpty
        out.meta.openGraph = tags.filter { k, _ in
            ["og:", "twitter:", "article:", "book:", "music:", "video:", "product:", "profile:", "al:"].contains { k.hasPrefix($0) }
        }.nilIfEmpty

        for node in ld { JSONLD.apply(node, to: &out, base: url) }

        out.kind = KindResolver.kind(for: url, ogType: tags["og:type"], ldTypes: Set(ld.flatMap(\.types)), metadata: out)
        return out
    }

    public static func absolute(_ string: String, base: URL) -> URL? {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.hasPrefix("data:"), !s.hasPrefix("javascript:") else { return nil }
        let u = URL(string: s, relativeTo: base)?.absoluteURL
        guard let u, var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        if c.scheme == "http" { c.scheme = "https" }
        guard c.scheme == "https" else { return nil }
        return c.url
    }

    static func icon(in root: HTMLNode, base: URL) -> URL? {
        var best: (URL, Int)?
        for node in root.all("link") {
            guard let rel = node["rel"]?.lowercased(), rel.contains("icon"), !rel.contains("mask"),
                  let href = node["href"], !href.lowercased().contains(".svg"), let u = absolute(href, base: base) else { continue }
            var size = node["sizes"]?.lowercased().split(separator: "x").first.flatMap { Int($0) } ?? 16
            if rel.contains("apple-touch") { size = max(size, 180) }
            if best == nil || size > best!.1 { best = (u, size) }
        }
        return best?.0 ?? URL(string: "/favicon.ico", relativeTo: base)?.absoluteURL
    }

    public static func feeds(in root: HTMLNode, base: URL) -> [URL] {
        root.all("link").compactMap { node in
            guard let type = node["type"]?.lowercased(), node["rel"]?.lowercased().contains("alternate") == true,
                  type.contains("rss") || type.contains("atom") || type.contains("feed+json"), let href = node["href"] else { return nil }
            let u = absolute(href, base: base)
            return u?.absoluteString.lowercased().contains("comments") == true ? nil : u
        }
    }
}

extension Collection {
    var nilIfEmpty: Self? { isEmpty ? nil : self }
}

/// One schema.org object.
struct JSONLDNode {
    let raw: [String: Any]

    var types: [String] {
        if let s = raw["@type"] as? String { return [s] }
        return raw["@type"] as? [String] ?? []
    }

    func string(_ key: String) -> String? { Self.string(raw[key]) }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: return HTMLEntities.decode(s).collapsedWhitespace.nilIfBlank
        case let n as NSNumber: return n.stringValue
        case let d as [String: Any]: return string(d["name"] ?? d["@value"] ?? d["url"])
        case let a as [Any]:
            let list = a.compactMap(string)
            return list.isEmpty ? nil : list.prefix(3).joined(separator: ", ")
        default: return nil
        }
    }

    func strings(_ key: String) -> [String] {
        switch raw[key] {
        case let a as [Any]: a.compactMap(Self.string)
        case let v?: Self.string(v).map { $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } } ?? []
        case nil: []
        }
    }

    func object(_ key: String) -> JSONLDNode? {
        if let d = raw[key] as? [String: Any] { return JSONLDNode(raw: d) }
        if let a = raw[key] as? [[String: Any]], let d = a.first { return JSONLDNode(raw: d) }
        return nil
    }

    func image(_ key: String = "image") -> String? {
        switch raw[key] {
        case let s as String: s
        case let d as [String: Any]: d["url"] as? String ?? d["contentUrl"] as? String
        case let a as [Any]:
            (a.first as? String) ?? (a.first as? [String: Any]).flatMap { $0["url"] as? String ?? $0["contentUrl"] as? String }
        default: nil
        }
    }
}

enum JSONLD {
    static func nodes(in root: HTMLNode) -> [JSONLDNode] {
        var out: [JSONLDNode] = []
        for script in root.all("script") where script["type"]?.lowercased().contains("ld+json") == true {
            var text = script.textContentRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            // Some sites (Letterboxd) wrap the JSON in CDATA comments.
            if text.hasPrefix("/*"), let end = text.range(of: "*/") { text = String(text[end.upperBound...]) }
            if text.hasSuffix("*/"), let start = text.range(of: "/*", options: .backwards) { text = String(text[..<start.lowerBound]) }
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else { continue }
            collect(json, into: &out)
        }
        return out
    }

    private static func collect(_ value: Any, into out: inout [JSONLDNode]) {
        if let a = value as? [Any] { a.forEach { collect($0, into: &out) } }
        guard let d = value as? [String: Any] else { return }
        if let graph = d["@graph"] { collect(graph, into: &out) }
        if d["@type"] != nil { out.append(JSONLDNode(raw: d)) }
    }

    /// Structured data is more precise than Open Graph for these types.
    static func apply(_ n: JSONLDNode, to out: inout LinkMetadata, base: URL) {
        let types = Set(n.types)
        func has(_ names: String...) -> Bool { !types.isDisjoint(with: names) }

        if has("Movie", "TVSeries", "TVEpisode", "TVSeason", "Book", "Product", "ProductGroup", "VideoGame", "MusicAlbum", "MusicRecording", "PodcastEpisode", "PodcastSeries", "SoftwareApplication") {
            if let name = n.string("name") { out.title = name }
            if let img = n.image(), let u = PageMetadataExtractor.absolute(img, base: base) {
                out.coverURL = u
                out.coverAspect = nil
            }
            if let g = n.strings("genre").nilIfEmpty { out.meta.genres = Array(g.prefix(4)) }
            if let rating = n.object("aggregateRating"), let v = rating.string("ratingValue").flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }) {
                out.meta.rating = v
                out.meta.ratingScale = rating.string("bestRating").flatMap(Double.init) ?? (v > 5 ? 10 : 5)
            }
        }
        if has("Movie", "TVSeries", "TVEpisode", "TVSeason") {
            out.meta.director = n.string("director") ?? out.meta.director
            out.subtitle = out.meta.director ?? out.subtitle
            out.meta.cast = n.strings("actor").nilIfEmpty.map { Array($0.prefix(5)) } ?? out.meta.cast
            out.meta.year = (n.string("dateCreated") ?? n.string("datePublished") ?? n.object("releasedEvent")?.string("startDate")).flatMap(year) ?? out.meta.year
        }
        if has("Book") {
            out.subtitle = n.string("author") ?? out.subtitle
            out.meta.isbn = n.string("isbn") ?? out.meta.isbn
            out.meta.pageCount = n.string("numberOfPages").flatMap { Int($0) } ?? out.meta.pageCount
            out.meta.publisher = n.string("publisher") ?? out.meta.publisher
            out.meta.year = n.string("datePublished").flatMap(year) ?? out.meta.year
        }
        if has("MusicAlbum", "MusicRecording") {
            out.subtitle = n.string("byArtist") ?? out.subtitle
            out.meta.year = n.string("datePublished").flatMap(year) ?? out.meta.year
        }
        if has("Product", "ProductGroup", "VideoGame", "SoftwareApplication") {
            out.subtitle = n.string("brand") ?? out.subtitle
            if let offer = n.object("offers") {
                let amount = offer.string("price") ?? offer.string("lowPrice") ?? offer.object("priceSpecification")?.string("price")
                if let amount { out.meta.price = PriceFormatting.format(amount: amount, currency: offer.string("priceCurrency") ?? offer.object("priceSpecification")?.string("priceCurrency")) }
            }
        }
        if has("VideoGame") { out.meta.platform = n.strings("gamePlatform").nilIfEmpty?.prefix(2).joined(separator: ", ") ?? out.meta.platform }
        if has("Article", "NewsArticle", "BlogPosting", "TechArticle", "Report", "ScholarlyArticle") {
            out.subtitle = out.subtitle ?? n.string("author")
            out.meta.publishedAt = out.meta.publishedAt ?? n.string("datePublished").flatMap(DateParsing.parse)
            out.siteName = out.siteName ?? n.string("publisher")
        }
        if has("VideoObject", "Movie", "MusicRecording", "PodcastEpisode", "TVEpisode"), out.meta.durationSeconds == nil {
            out.meta.durationSeconds = n.string("duration").flatMap(DateParsing.isoDuration)
        }
        if has("VideoObject"), out.coverURL == nil, let t = n.image("thumbnailUrl") { out.coverURL = PageMetadataExtractor.absolute(t, base: base) }
    }

    private static func year(_ s: String) -> Int? {
        guard let v = Int(s.prefix(4)), (1000...2100).contains(v) else { return nil }
        return v
    }
}

extension HTMLNode {
    /// Script contents, which `textContent` skips on purpose.
    var textContentRaw: String { children.filter(\.isText).map(\.text).joined() }
}

public enum PriceFormatting {
    public static func format(amount: String, currency: String?) -> String? {
        var s = amount.trimmingCharacters(in: .whitespaces)
        if s.contains(","), s.contains(".") {
            // Whichever separator comes last is the decimal one.
            if s.lastIndex(of: ",")! > s.lastIndex(of: ".")! {
                s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                s = s.replacingOccurrences(of: ",", with: "")
            }
        } else if s.contains(",") {
            s = s.replacingOccurrences(of: ",", with: ".")
        }
        guard let v = Double(s) else { return nil }
        if v == 0 { return String(localized: "Grátis") }
        guard let currency, currency.count == 3 else { return v.formatted(.number.precision(.fractionLength(0...2))) }
        return v.formatted(.currency(code: currency.uppercased()).precision(.fractionLength(v == v.rounded() ? 0 : 2)))
    }
}

public enum DateParsing {
    public static func parse(_ string: String) -> Date? {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let d = try? Date(s, strategy: .iso8601) { return d }
        if let d = try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm Z", "dd MMM yyyy HH:mm:ss Z",
                       "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mmZ", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd", "MMMM d, yyyy", "MMM d, yyyy", "yyyy/MM/dd"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// PT1H2M3S
    public static func isoDuration(_ s: String) -> Int? {
        guard let m = s.uppercased().firstMatch(of: /P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:([\d.]+)S)?/) else { return Int(s) }
        let d = m.1.flatMap { Int($0) } ?? 0, h = m.2.flatMap { Int($0) } ?? 0, min = m.3.flatMap { Int($0) } ?? 0
        let total = d * 86_400 + h * 3600 + min * 60 + Int(m.4.flatMap { Double($0) } ?? 0)
        return total > 0 ? total : nil
    }

    /// 1:02:33, 12:04 or 754
    public static func clock(_ s: String) -> Int {
        s.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
    }
}
