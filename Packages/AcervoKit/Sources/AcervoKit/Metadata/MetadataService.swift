import Foundation

/// Learns everything it can about a link, from fastest to most expensive.
public struct MetadataService: Sendable {
    public static let shared = MetadataService()
    let http: HTTPClient

    public init(http: HTTPClient = .shared) { self.http = http }

    /// Offline guess, instant.
    public func guess(_ url: URL) -> LinkMetadata {
        let clean = URLNormalizer.clean(url)
        var m = LinkMetadata(url: clean)
        m.kind = KindResolver.kind(forAddress: clean)
        if let id = YouTube.videoID(in: clean) {
            m.meta.embed = "youtube:\(id)"
            m.coverURL = YouTube.fallbackThumbnail(id)
            m.coverAspect = 16.0 / 9
        }
        return m
    }

    /// `html` may come from the Safari extension, already rendered and signed in.
    public func fetch(_ url: URL, html provided: String? = nil, allowRendering: Bool = true) async -> LinkMetadata {
        var clean = URLNormalizer.clean(url)
        if SocialNetwork.isShortLink(clean), let r = try? await http.get(clean) { clean = URLNormalizer.clean(r.url) }
        var out = LinkMetadata(url: clean)

        if KindResolver.kind(forAddress: clean) == .image, ["jpg", "jpeg", "png", "gif", "webp", "heic", "avif"].contains(clean.pathExtension.lowercased()) {
            out.kind = .image
            out.coverURL = clean
            out.title = clean.deletingPathExtension().lastPathComponent.removingPercentEncoding?.replacing(/[-_]+/, with: " ")
            out.siteName = URLNormalizer.displayHost(clean)
            return out
        }

        let provider = Providers.provider(for: clean)
        let address = clean
        async let embedded = allowRendering ? SocialNetwork.post(at: address)?.read(from: address) : nil
        if let provider, let known = try? await provider.fetch(clean, http: http) { out = known }
        if var post = await embedded {
            post.fill(from: out)
            return await finish(post)
        }
        if let provider, provider.isComplete, !out.isThin { return await finish(out) }

        var page: (html: String, url: URL)? = provided.map { ($0, clean) }
        if page == nil, let r = try? await http.get(clean), (200..<400).contains(r.status) {
            if r.contentType.contains("image/") {
                out.kind = .image
                out.coverURL = clean
                out.title = out.title ?? clean.lastPathComponent
                return await finish(out)
            }
            if r.contentType.contains("html") || r.contentType.isEmpty { page = (r.html, r.url) }
        }
        if let page { merge(&out, html: page.html, url: page.url, original: clean) }

        if out.isThin, allowRendering, provided == nil, let rendered = await RenderedPageLoader.html(for: clean) {
            var second = LinkMetadata(url: clean)
            merge(&second, html: rendered.html, url: rendered.url, original: clean)
            if !second.isThin { second.fill(from: out); out = second }
        }
        return await finish(out)
    }

    private func merge(_ out: inout LinkMetadata, html: String, url: URL, original: URL) {
        let root = HTMLParser.parse(html)
        // Short links resolve to their destination, which decides the kind.
        let redirected = URLNormalizer.displayHost(url) != URLNormalizer.displayHost(original)
        var found = PageMetadataExtractor.extract(from: root, url: url)
        if redirected, out.title == nil { out.url = URLNormalizer.clean(url) }
        found.url = out.url
        if out.kind == .video, let text = YouTube.fullDescription(in: html) { found.excerpt = text }
        if let title = found.title { found.title = Self.tidy(title, site: found.siteName, url: original) }
        if let title = out.title { out.title = Self.tidy(title, site: found.siteName, url: original) }
        if out.article == nil, [.article, .link, nil].contains(out.kind ?? found.kind) {
            var merged = out
            merged.fill(from: found)
            if let doc = ReaderExtractor.extract(from: root, url: url, metadata: merged) {
                found.article = doc
                found.meta.readingMinutes = doc.readingMinutes
                if found.kind == .link, doc.wordCount > 350 { found.kind = .article }
            }
        }
        out.fill(from: found)
    }

    private func finish(_ m: LinkMetadata) async -> LinkMetadata {
        var out = m
        if out.kind == .book, out.coverURL == nil, let isbn = out.meta.isbn, let book = await BookCatalog.lookup(isbn: isbn, http: http) { out.fill(from: book) }
        if out.kind == .music, out.meta.audioURL == nil, let title = out.title, let artist = out.subtitle, out.meta.embed?.contains(":album:") != true,
           let match = await ITunes.preview(title: title, artist: artist, http: http) {
            out.meta.audioURL = match.previewUrl
            out.meta.audioIsPreview = true
        }
        // The front page of a site is a place, not a reading.
        if out.kind == .article, out.url.path().count <= 1, out.url.query() == nil { out.kind = .link; out.article = nil; out.meta.readingMinutes = nil }
        if out.isThin { out.title = LinkMetadata.title(fromSlugOf: out.url); out.excerpt = nil }
        // A site that did not answer still tells what it is by its address.
        if out.kind == nil { out.kind = guess(out.url).kind }
        // The name of the network alone is a wall, not a post.
        if out.kind == .social, out.body == nil, let t = out.title?.folded, t == out.siteName?.folded || Self.shells.contains(t) { out.title = nil }
        if out.kind == .social, (out.title ?? "").count < 3, let handle = out.url.pathComponents.dropFirst().first, handle.count > 1 { out.title = handle.hasPrefix("@") ? handle : "@" + handle }
        if let t = out.title { out.title = HTMLEntities.decode(t).replacingOccurrences(of: "\u{200E}", with: "").collapsedWhitespace }
        if let e = out.excerpt { out.excerpt = out.kind == .video ? HTMLEntities.decode(e).trimmingCharacters(in: .whitespacesAndNewlines) : HTMLEntities.decode(e).collapsedWhitespace }
        if out.excerpt == out.title { out.excerpt = nil }
        return out
    }

    private static let shells: Set<String> = ["instagram", "threads", "x", "facebook", "reddit", "linkedin", "tiktok", "tiktok - make your day", "login • instagram"]

    /// Networks move their pictures around every few days, so the face goes into the item itself, small.
    func keepingFace(_ m: LinkMetadata) async -> LinkMetadata {
        guard m.kind == .social, let url = m.meta.avatarURL.flatMap(URL.init(string:)), url.scheme != "data", let data = await image(at: url),
              let small = CoverImage.downsample(data, maxPixel: 144).flatMap({ CoverImage.jpeg($0, quality: 0.72) }), small.count < 60_000 else { return m }
        var out = m
        out.meta.avatarURL = "data:image/jpeg;base64," + small.base64EncodedString()
        return out
    }

    /// "Title | Site", "Title - Site" and "Title – Site, its slogan" become "Title".
    public static func tidy(_ title: String, site: String?, url: URL) -> String {
        let squash = { (s: String) in s.folded.filter { $0.isLetter || $0.isNumber } }
        let labels: [String] = URLNormalizer.displayHost(url).components(separatedBy: ".").dropLast()
        let host = squash(labels.max { $0.count < $1.count } ?? "")
        let name = squash(site ?? "")
        var cut: String.Index?
        for sep in [" | ", " - ", " – ", " — ", " · ", " : "] {
            guard let r = title.range(of: sep, options: .backwards), title.distance(from: title.startIndex, to: r.lowerBound) > 1 else { continue }
            let tail = squash(String(title[r.upperBound...]))
            let isSite = (name.count > 1 && tail == name) || (name.count > 3 && tail.hasPrefix(name)) || (host.count > 3 && tail.hasPrefix(host))
            if isSite { cut = min(cut ?? r.lowerBound, r.lowerBound) }
        }
        return cut.map { String(title[..<$0]) } ?? title
    }

    public func image(at url: URL) async -> Data? {
        if url.scheme == "data" { return url.absoluteString.split(separator: ",", maxSplits: 1).last.flatMap { Data(base64Encoded: String($0)) } }
        guard let r = try? await http.get(url, accept: "image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8", limit: 30 << 20), r.status == 200, r.data.count > 200 else { return nil }
        return r.data
    }
}
