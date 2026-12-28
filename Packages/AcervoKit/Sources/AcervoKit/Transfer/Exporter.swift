import Foundation
import SwiftData

/// The complete library in one open JSON file, photos included.
public struct Backup: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public var id: UUID
        public var url: String?
        public var kind: ItemKind
        public var kindIsManual: Bool?
        public var title: String
        public var subtitle: String?
        public var excerpt: String?
        public var summary: String?
        public var body: String?
        public var remark: String?
        public var siteName: String?
        public var tags: [String]?
        public var collections: [UUID]?
        public var coverURL: String?
        public var coverAspect: Double?
        public var palette: [HexColor]?
        public var iconURL: String?
        public var meta: ItemMeta?
        public var highlights: [Highlight]?
        public var createdAt: Date
        public var isFavorite: Bool?
        public var isArchived: Bool?
        public var isLater: Bool?
        public var progress: Double?
        /// Only for images the person added; web covers are downloaded again.
        public var image: Data?
    }
    public struct Shelf: Codable, Sendable { public var id: UUID; public var name: String; public var symbol: String; public var rule: SmartRule?; public var sortIndex: Int }
    public struct FeedEntry: Codable, Sendable { public var title: String; public var url: String; public var site: String?; public var icon: String?; public var kind: FeedKind }

    public var app = "Acervo"
    public var version = 1
    public var exportedAt = Date.now
    public var items: [Entry]
    public var collections: [Shelf]
    public var feeds: [FeedEntry]
}

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case backup, html, csv, markdown, opml
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .backup: String(localized: "Cópia completa (JSON)")
        case .html: String(localized: "Favoritos de navegador (HTML)")
        case .csv: String(localized: "Planilha (CSV)")
        case .markdown: String(localized: "Texto (Markdown)")
        case .opml: String(localized: "Feeds (OPML)")
        }
    }

    public var detail: String {
        switch self {
        case .backup: String(localized: "Tudo, com coleções, notas, trechos e imagens. Volta inteiro para o Acervo.")
        case .html: String(localized: "Abre no Safari, Chrome, Firefox e Raindrop.io.")
        case .csv: String(localized: "Abre no Numbers e no Excel.")
        case .markdown: String(localized: "Para o Obsidian, o Notion ou qualquer editor.")
        case .opml: String(localized: "Para outro leitor de RSS.")
        }
    }

    public var fileExtension: String {
        switch self {
        case .backup: "json"
        case .html: "html"
        case .csv: "csv"
        case .markdown: "md"
        case .opml: "opml"
        }
    }
}

@MainActor
public enum Exporter {
    public static func export(_ format: ExportFormat, items: [Item], collections: [ItemCollection], feeds: [Feed]) throws -> Data {
        switch format {
        case .backup: try JSONEncoder.acervo.encode(backup(items, collections, feeds))
        case .html: Data(html(items, collections).utf8)
        case .csv: Data(csv(items, collections).utf8)
        case .markdown: Data(markdown(items, collections).utf8)
        case .opml: Data(opml(feeds).utf8)
        }
    }

    static func backup(_ items: [Item], _ collections: [ItemCollection], _ feeds: [Feed]) -> Backup {
        Backup(
            items: items.map { i in
                Backup.Entry(id: i.id, url: i.urlString, kind: i.kind, kindIsManual: i.kindIsManual ? true : nil, title: i.title, subtitle: i.subtitle.nilIfBlank,
                             excerpt: i.excerpt.nilIfBlank, summary: i.summary.nilIfBlank, body: i.body.nilIfBlank, remark: i.remark.nilIfBlank, siteName: i.siteName.nilIfBlank,
                             tags: i.tags.nilIfEmpty, collections: i.collectionIDs.nilIfEmpty, coverURL: i.coverURLString, coverAspect: i.coverAspect, palette: i.palette.nilIfEmpty,
                             iconURL: i.iconURLString, meta: i.meta, highlights: i.highlights.nilIfEmpty, createdAt: i.createdAt, isFavorite: i.isFavorite ? true : nil,
                             isArchived: i.isArchived ? true : nil, isLater: i.isLater ? true : nil, progress: i.progress > 0 ? i.progress : nil,
                             image: i.ownsCover ? try? Data(contentsOf: CoverStore.url(for: i.id)) : nil)
            },
            collections: collections.map { .init(id: $0.id, name: $0.name, symbol: $0.symbol, rule: $0.rule, sortIndex: $0.sortIndex) },
            feeds: feeds.map { .init(title: $0.title, url: $0.urlString, site: $0.siteURLString, icon: $0.iconURLString, kind: $0.kind) }
        )
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func html(_ items: [Item], _ collections: [ItemCollection]) -> String {
        var out = "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n"
        func line(_ i: Item) -> String {
            guard let u = i.urlString else { return "" }
            var s = "<DT><A HREF=\"\(escape(u))\" ADD_DATE=\"\(Int(i.createdAt.timeIntervalSince1970))\""
            if !i.tags.isEmpty { s += " TAGS=\"\(escape(i.tags.joined(separator: ",")))\"" }
            if i.isFavorite { s += " important=\"true\"" }
            s += ">\(escape(i.displayTitle))</A>\n"
            if let d = i.remark.nilIfBlank ?? i.excerpt.nilIfBlank { s += "<DD>\(escape(d.collapsedWhitespace))\n" }
            return s
        }
        var placed = Set<UUID>()
        for c in collections where !c.isSmart {
            let inside = items.filter { $0.collectionIDs.contains(c.id) && placed.insert($0.id).inserted }
            guard !inside.isEmpty else { continue }
            out += "<DT><H3>\(escape(c.name))</H3>\n<DL><p>\n" + inside.map(line).joined() + "</DL><p>\n"
        }
        out += items.filter { !placed.contains($0.id) }.map(line).joined()
        return out + "</DL><p>\n"
    }

    static func csv(_ items: [Item], _ collections: [ItemCollection]) -> String {
        let names = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0.name) })
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let head = "title,url,kind,author,note,content,excerpt,tags,collection,created,favorite"
        let body = items.map { i in
            [i.title, i.urlString ?? "", i.kindRaw, i.subtitle, i.remark, i.body, i.excerpt, i.tags.joined(separator: ","),
             i.collectionIDs.compactMap { names[$0] }.first ?? "", i.createdAt.formatted(.iso8601), i.isFavorite ? "true" : "false"].map(q).joined(separator: ",")
        }
        return ([head] + body).joined(separator: "\n") + "\n"
    }

    static func markdown(_ items: [Item], _ collections: [ItemCollection]) -> String {
        var out = "# Acervo\n"
        for kind in ItemKind.allCases {
            let group = items.filter { $0.kind == kind }
            guard !group.isEmpty else { continue }
            out += "\n## \(kind.pluralTitle)\n\n"
            for i in group {
                out += i.urlString.map { "- [\(i.displayTitle.replacingOccurrences(of: "]", with: "\\]"))](\($0))" } ?? "- **\(i.displayTitle)**"
                if let s = i.subtitle.nilIfBlank { out += ", \(s)" }
                if !i.tags.isEmpty { out += "  " + i.tags.map { "#" + $0.replacingOccurrences(of: " ", with: "-") }.joined(separator: " ") }
                out += "\n"
                for text in [i.summary, i.remark, kind == .note || kind == .code ? i.body : ""].compactMap(\.nilIfBlank) {
                    out += text.split(separator: "\n").map { "  > \($0)" }.joined(separator: "\n") + "\n"
                }
                for h in i.highlights { out += "  > ==\(h.text.collapsedWhitespace)==\n" }
            }
        }
        return out
    }

    static func opml(_ feeds: [Feed]) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\"><head><title>Acervo</title></head><body>\n"
            + feeds.map { "<outline type=\"rss\" text=\"\(escape($0.title))\" title=\"\(escape($0.title))\" xmlUrl=\"\(escape($0.urlString))\" htmlUrl=\"\(escape($0.siteURLString ?? ""))\"/>" }.joined(separator: "\n")
            + "\n</body></opml>\n"
    }
}

extension Library {
    public struct ImportResult: Sendable, Equatable { public var added = 0, skipped = 0, feeds = 0; public init() {} }

    /// Adds everything at once, then learns about the links in the background.
    public func run(_ plan: ImportPlan, progress: @MainActor (Double) -> Void = { _ in }) async -> ImportResult {
        var result = ImportResult()
        var known = Set(allItems(includingTrash: true).compactMap(\.normalizedURL))
        var knownIDs = Set(allItems(includingTrash: true).map(\.id))
        let knownFeeds = Set(((try? context.fetch(FetchDescriptor<Feed>())) ?? []).map(\.urlString))

        if let b = plan.backup {
            let shelves = Set(collections().map(\.id))
            for s in b.collections where !shelves.contains(s.id) {
                context.insert(ItemCollection(id: s.id, name: s.name, symbol: s.symbol, sortIndex: s.sortIndex, rule: s.rule))
            }
            for (n, e) in b.items.enumerated() {
                let url = e.url.flatMap(URL.init(string:))
                if knownIDs.contains(e.id) || url.map({ known.contains(URLNormalizer.key(for: $0)) }) == true { result.skipped += 1; continue }
                let i = Item(id: e.id, url: url, kind: e.kind, title: e.title, body: e.body ?? "", createdAt: e.createdAt)
                i.kindIsManual = e.kindIsManual ?? false
                i.subtitle = e.subtitle ?? ""; i.excerpt = e.excerpt ?? ""; i.summary = e.summary ?? ""; i.remark = e.remark ?? ""; i.siteName = e.siteName ?? ""
                i.tags = e.tags ?? []; i.collectionIDs = e.collections ?? []; i.coverURLString = e.coverURL; i.coverAspect = e.coverAspect ?? 0
                i.palette = e.palette ?? []; i.iconURLString = e.iconURL; if let m = e.meta { i.meta = m }; i.highlights = e.highlights ?? []
                i.isFavorite = e.isFavorite ?? false; i.isArchived = e.isArchived ?? false; i.isLater = e.isLater ?? false; i.progress = e.progress ?? 0
                if let image = e.image { i.ownsCover = true; store(cover: image, on: i) }
                i.state = url == nil ? .ready : .pending
                i.refreshSearchText()
                context.insert(i)
                knownIDs.insert(e.id)
                if let k = i.normalizedURL { known.insert(k) }
                result.added += 1
                if n % 100 == 0 { progress(Double(n) / Double(b.items.count)); await Task.yield() }
            }
            for f in b.feeds where !knownFeeds.contains(f.url) {
                guard let u = URL(string: f.url) else { continue }
                let feed = Feed(url: u, title: f.title, kind: f.kind)
                feed.siteURLString = f.site; feed.iconURLString = f.icon
                context.insert(feed)
                result.feeds += 1
            }
        } else {
            var shelves = Dictionary(collections().filter { !$0.isSmart }.map { ($0.name.folded, $0) }, uniquingKeysWith: { a, _ in a })
            for (n, r) in plan.records.enumerated() {
                if let u = r.url, !known.insert(URLNormalizer.key(for: u)).inserted { result.skipped += 1; continue }
                let clean = r.url.map(URLNormalizer.clean)
                let kind = r.kind ?? clean.map { KindResolver.kind(forAddress: $0) ?? .link } ?? KindResolver.kind(forText: r.body)
                let i = Item(url: clean, kind: kind, title: r.title, body: r.body, createdAt: r.createdAt ?? .now)
                i.excerpt = r.excerpt; i.remark = r.remark; i.tags = r.tags; i.isFavorite = r.isFavorite; i.isArchived = r.isArchived
                if let name = r.folder?.nilIfBlank {
                    let shelf = shelves[name.folded] ?? {
                        let c = ItemCollection(name: name, sortIndex: shelves.count)
                        context.insert(c)
                        shelves[name.folded] = c
                        return c
                    }()
                    i.collectionIDs = [shelf.id]
                }
                i.refreshSearchText()
                context.insert(i)
                result.added += 1
                if n % 100 == 0 { progress(Double(n) / Double(plan.records.count)); await Task.yield() }
            }
            for f in plan.feeds where !knownFeeds.contains(f.url.absoluteString) {
                context.insert(Feed(url: f.url, title: f.title))
                result.feeds += 1
            }
        }
        try? context.save()
        progress(1)
        onLocalChange?()
        writeSnapshot()
        resumePending()
        return result
    }
}
