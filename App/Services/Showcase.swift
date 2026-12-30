#if DEBUG && targetEnvironment(simulator)
import AcervoKit
import Foundation

/// Rebuilds the simulator's library from `store/showcase/<language>.json`, for the App Store pictures.
/// Runs only with ACERVO_SHOWCASE=<path to the file>, and never outside the simulator.
enum Showcase {
    private struct Shelf: Decodable { var name: String; var symbol: String; var smart: SmartRule? }
    private struct Piece: Decodable {
        var kind: ItemKind; var title: String; var subtitle, excerpt, summary, body, site, url, image: String?
        var tags: [String]?; var hours: Double; var favorite, later: Bool?; var progress: Double?; var shelves: [Int]?
        var meta: ItemMeta?; var article: [[String]]?; var highlight: Int?; var remark: String?
    }
    private struct Entry: Decodable { var title: String; var author, excerpt, image: String?; var hours: Double; var read: Bool?; var seconds: Int?; var video: Bool? }
    private struct Source: Decodable { var title: String; var kind: FeedKind; var entries: [Entry] }
    private struct Content: Decodable { var reader: String; var shelves: [Shelf]; var items: [Piece]; var feeds: [Source] }

    static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }

    static func fill(_ app: AppModel) {
        guard let path = ProcessInfo.processInfo.environment["ACERVO_SHOWCASE"] else { return }
        let file = URL(filePath: path), images = file.deletingLastPathComponent().appending(path: "images")
        let content: Content
        do { content = try JSONDecoder.acervo.decode(Content.self, from: Data(contentsOf: file)) } catch { fatalError("\(error)") }
        let lib = app.library, context = lib.context
        app.preferences.hasOnboarded = true
        app.preferences.ownerName = content.reader

        lib.deleteForever(lib.allItems(includingTrash: true))
        lib.collections().forEach(lib.delete)
        try? context.delete(model: FeedEntry.self)
        try? context.delete(model: Feed.self)
        try? context.save()

        let shelves = content.shelves.map { lib.createCollection(name: $0.name, symbol: $0.symbol, rule: $0.smart) }
        for (n, p) in content.items.enumerated() {
            let item = Item(id: id(n + 1), url: p.url.flatMap(URL.init(string:)), kind: p.kind, title: p.title, body: p.body ?? "", createdAt: .now.addingTimeInterval(-p.hours * 3600))
            item.kindIsManual = true
            item.state = .ready
            item.subtitle = p.subtitle ?? ""; item.excerpt = p.excerpt ?? ""; item.summary = p.summary ?? ""; item.siteName = p.site ?? ""; item.remark = p.remark ?? ""
            item.tags = p.tags ?? []
            item.isFavorite = p.favorite ?? false; item.isLater = p.later ?? false; item.progress = p.progress ?? 0
            item.meta = p.meta ?? ItemMeta()
            if let i = p.image, let data = try? Data(contentsOf: images.appending(path: i + ".jpg")) { lib.store(cover: data, on: item); item.ownsCover = true }
            if let a = p.article {
                let blocks: [ReaderBlock] = a.map { b in
                    switch b[0] {
                    case "h": .heading(level: 2, runs: [InlineRun(b[1])])
                    case "q": .quote([InlineRun(b[1])])
                    case "i": .image(url: images.appending(path: b[1] + ".jpg"), caption: b[2], aspect: Double(b[3]))
                    default: .paragraph([InlineRun(b[1])])
                    }
                }
                ArticleStore.save(ReaderDocument(title: p.title, byline: p.subtitle, siteName: p.site, publishedAt: item.createdAt, url: item.url, blocks: blocks), for: item.id)
                item.hasOfflineCopy = true
                if let h = p.highlight { item.highlights = [Highlight(text: a[h][1], blockIndex: h)] }
            }
            context.insert(item)
            for s in p.shelves ?? [] { lib.place(item, in: shelves[s]) }
            item.refreshSearchText()
        }
        for (n, f) in content.feeds.enumerated() {
            let feed = Feed(id: id(900 + n), url: URL(string: "https://feed\(n).example/rss")!, title: f.title, kind: f.kind)
            feed.fetchedAt = .now
            context.insert(feed)
            for (m, e) in f.entries.enumerated() {
                var parsed = ParsedEntry()
                parsed.guid = "\(m)"; parsed.title = e.title; parsed.author = e.author ?? ""; parsed.excerpt = e.excerpt ?? ""
                parsed.url = URL(string: "https://feed\(n).example/\(m)")
                parsed.imageURL = e.image.map { images.appending(path: $0 + ".jpg") }
                parsed.durationSeconds = e.seconds ?? 0
                if e.video == true { parsed.videoID = "showcase\(m)" }
                if f.kind == .podcast { parsed.audioURL = URL(string: "https://feed\(n).example/\(m).mp3") }
                parsed.publishedAt = .now.addingTimeInterval(-e.hours * 3600)
                let entry = FeedEntry(feedID: feed.id, parsed: parsed)
                entry.isRead = e.read ?? false
                context.insert(entry)
            }
        }
        try? context.save()
    }
}
#endif
