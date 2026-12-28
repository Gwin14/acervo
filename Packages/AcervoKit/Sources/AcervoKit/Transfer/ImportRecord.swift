import Foundation

public struct ImportRecord: Sendable, Hashable {
    public var url: URL?
    public var title = ""
    public var body = ""
    public var remark = ""
    public var excerpt = ""
    public var tags: [String] = []
    public var folder: String?
    public var createdAt: Date?
    public var isFavorite = false
    public var isArchived = false
    public var kind: ItemKind?
    public init() {}
}

public struct ImportPlan: Sendable {
    public enum Source: String, Sendable { case browser, csv, json, opml, text }
    public var source: Source
    public var records: [ImportRecord] = []
    public var feeds: [(title: String, url: URL)] = []
    public var backup: Backup?

    public var count: Int { backup.map { $0.items.count } ?? records.count }
    public var folderCount: Int { backup.map { $0.collections.count } ?? Set(records.compactMap(\.folder)).count }
    public var feedCount: Int { backup.map { $0.feeds.count } ?? feeds.count }
    public var isEmpty: Bool { count == 0 && feedCount == 0 }
}

public enum TransferError: LocalizedError, Sendable {
    case unreadable, empty
    public var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "Não reconhecemos o formato deste arquivo.")
        case .empty: String(localized: "O arquivo não tem nenhum link para importar.")
        }
    }
}

/// Reads exports from Safari, Chrome, Firefox, Raindrop.io, Pocket, Instapaper,
/// mymind, GoodLinks, Feedly and Acervo itself.
public enum Importer {
    public static func read(_ data: Data, fileName: String) throws -> ImportPlan {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{FEFF}", with: "")
        let head = text.prefix(600).lowercased()
        let plan: ImportPlan
        if ext == "json" || head.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
            guard let b = try? JSONDecoder.acervo.decode(Backup.self, from: data) else { throw TransferError.unreadable }
            plan = ImportPlan(source: .json, backup: b)
        } else if ext == "opml" || head.contains("<opml") {
            plan = ImportPlan(source: .opml, feeds: opml(text))
        } else if ext == "html" || ext == "htm" || head.contains("netscape-bookmark") || head.contains("<!doctype html") {
            plan = ImportPlan(source: .browser, records: browser(text))
        } else if ext == "csv" || head.split(separator: "\n").first?.contains(",") == true && head.contains("url") {
            plan = ImportPlan(source: .csv, records: csv(text))
        } else {
            plan = ImportPlan(source: .text, records: URLNormalizer.allURLs(in: text).map { var r = ImportRecord(); r.url = $0; return r })
        }
        guard !plan.isEmpty else { throw TransferError.empty }
        return plan
    }

    // MARK: Browser bookmarks

    static func browser(_ html: String) -> [ImportRecord] {
        var out: [ImportRecord] = []
        var heading: String?
        let ignored: Set<String> = ["bookmarks", "bookmarks bar", "bookmarks menu", "other bookmarks", "favorites", "favoritos", "barra de favoritos", "outros favoritos", "menu de favoritos", "unread", "read archive", "imported"]

        func walk(_ node: HTMLNode, folder: String?) {
            for child in node.children {
                switch child.tag {
                case "h1", "h3": heading = child.innerText.nilIfBlank
                case "dl", "ul":
                    let name = heading.flatMap { ignored.contains($0.folded) ? nil : $0 } ?? folder
                    heading = nil
                    walk(child, folder: name)
                case "a":
                    guard let href = child["href"], let url = URL(string: href), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
                    var r = ImportRecord()
                    r.url = url
                    let title = child.innerText
                    r.title = title == href ? "" : title
                    r.folder = folder
                    r.tags = (child["tags"] ?? "").split(separator: ",").map { String($0) }
                    if let t = (child["add_date"] ?? child["time_added"]).flatMap(Double.init), t > 0 { r.createdAt = Date(timeIntervalSince1970: t > 4_000_000_000 ? t / 1000 : t) }
                    r.isFavorite = child["important"] == "true"
                    out.append(r)
                case "dd":
                    // Firefox and Raindrop keep the description after the link.
                    if let text = child.children.first(where: \.isText)?.text.collapsedWhitespace.nilIfBlank, !out.isEmpty { out[out.count - 1].excerpt = text }
                    walk(child, folder: folder)
                default: walk(child, folder: folder)
                }
            }
        }
        walk(HTMLParser.parse(html), folder: nil)
        return out
    }

    // MARK: CSV

    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var it = text.replacingOccurrences(of: "\r\n", with: "\n").makeIterator()
        var pushed: Character?
        while let c = pushed ?? it.next() {
            pushed = nil
            if quoted {
                if c == "\"" {
                    let next = it.next()
                    if next == "\"" { field.append("\"") } else { quoted = false; pushed = next }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": quoted = true
                case ",": row.append(field); field = ""
                case "\n", "\r": row.append(field); field = ""; rows.append(row); row = []
                default: field.append(c)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { $0.contains { !$0.isEmpty } }
    }

    static func csv(_ text: String) -> [ImportRecord] {
        let all = rows(text)
        guard let header = all.first?.map({ $0.folded.trimmingCharacters(in: .whitespaces) }) else { return [] }
        func column(_ names: String...) -> Int? { names.lazy.compactMap { header.firstIndex(of: $0) }.first }
        let cURL = column("url", "link", "resolved_url", "given_url"), cTitle = column("title", "name", "titulo"), cNote = column("note", "notes", "nota", "selection")
        let cExcerpt = column("excerpt", "description", "descricao"), cTags = column("tags", "labels"), cFolder = column("folder", "collection", "colecao", "pasta")
        let cDate = column("created", "time_added", "timestamp", "date", "created_at", "saved_at", "criado"), cFav = column("favorite", "favorita", "starred", "favorito"), cStatus = column("status")
        let cBody = column("content", "text", "texto"), cKind = column("kind", "tipo")

        return all.dropFirst().compactMap { row in
            func value(_ i: Int?) -> String { i.flatMap { $0 < row.count ? row[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            var r = ImportRecord()
            r.url = URL(string: value(cURL)).flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil }
            r.title = value(cTitle)
            r.remark = value(cNote)
            r.excerpt = value(cExcerpt)
            r.body = value(cBody)
            r.tags = value(cTags).split(whereSeparator: { $0 == "," || $0 == "|" || $0 == ";" }).map(String.init)
            r.folder = value(cFolder).nilIfBlank.flatMap { ["unsorted", "unread", "archive"].contains($0.folded) ? nil : $0 }
            let date = value(cDate)
            r.createdAt = Double(date).map { Date(timeIntervalSince1970: $0) } ?? DateParsing.parse(date)
            r.isFavorite = ["true", "1", "yes", "sim"].contains(value(cFav).folded)
            r.isArchived = value(cStatus).folded == "archive" || value(cFolder).folded == "archive"
            r.kind = ItemKind(rawValue: value(cKind))
            if r.url == nil {
                guard !r.body.isEmpty || !r.remark.isEmpty else { return nil }
                if r.body.isEmpty { r.body = r.remark; r.remark = "" }
            }
            return r
        }
    }

    // MARK: OPML

    static func opml(_ text: String) -> [(title: String, url: URL)] {
        HTMLParser.parse(text).all("outline").compactMap { n in
            guard let u = n["xmlurl"].flatMap(URL.init(string:)) else { return nil }
            return (n["title"] ?? n["text"] ?? URLNormalizer.displayHost(u), u)
        }
    }
}
