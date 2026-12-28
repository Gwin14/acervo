import Foundation

/// Finds the article inside a page and rebuilds it as native blocks.
public enum ReaderExtractor {
    private static let dropTags: Set<String> = [
        "script", "style", "noscript", "nav", "footer", "form", "button", "input", "select", "textarea", "svg", "template", "dialog", "object", "canvas", "link", "meta", "map",
    ]
    private static let unlikelyParts = [
        "comment", "disqus", "share", "social", "related", "recommend", "promo", "newsletter", "subscribe", "sidebar", "cookie", "consent", "banner", "popup",
        "modal", "breadcrumb", "pagination", "advert", "sponsor", "outbrain", "taboola", "toolbar", "masthead", "site-header", "menu", "skip-link", "author-bio",
        "read-more", "mw-editsection", "navbox", "metadata", "noprint", "reflist", "mw-references", "hatnote", "ambox", "sistersitebox", "screen-reader", "sr-only",
        "visually-hidden", "byline", "dateline", "post-meta", "tags-list",
    ]
    private static let unlikelyWords: Set<Substring> = ["ad", "ads", "toc"]
    private static let likelyParts = ["article", "body", "content", "entry", "main", "post", "text", "story", "prose", "markdown"]

    /// Wiki upkeep boxes. They go even when their class also says "content".
    private static let wikiChrome = ["ambox", "hatnote", "navbox", "mw-editsection", "noprint", "reflist", "mw-references", "sistersitebox"]
    private static func isClutter(_ names: String) -> Bool { wikiChrome.contains { names.contains($0) } || (isUnlikely(names) && !isLikely(names)) }

    private static func isUnlikely(_ names: String) -> Bool {
        guard names.count > 1 else { return false }
        return unlikelyParts.contains { names.contains($0) }
            || names.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { unlikelyWords.contains($0) }
    }

    private static func isLikely(_ names: String) -> Bool { likelyParts.contains { names.contains($0) } }

    /// Returns nil when the page has no real article.
    public static func extract(from root: HTMLNode, url: URL, metadata: LinkMetadata? = nil) -> ReaderDocument? {
        guard let node = bestNode(in: root) else { return nil }
        let doc = document(from: node, url: url, title: metadata?.title, metadata: metadata, language: root.first("html")?["lang"])
        guard let doc, doc.wordCount >= 120 else { return nil }
        return doc
    }

    public static func document(from node: HTMLNode, url: URL, title: String? = nil, metadata: LinkMetadata? = nil, language: String? = nil) -> ReaderDocument? {
        var builder = Builder(base: url)
        builder.walk(node, style: InlineRun(""))
        builder.flush()
        var blocks = builder.blocks

        // The title is drawn by the reader itself.
        if let title = title?.folded.collapsedWhitespace, !title.isEmpty {
            func repeats(_ b: ReaderBlock) -> Bool {
                switch b { case .heading, .paragraph: b.plainText?.folded.collapsedWhitespace == title; default: false }
            }
            for i in blocks.indices.prefix(4).reversed() where repeats(blocks[i]) { blocks.remove(at: i) }
        }
        if !builder.facts.isEmpty { blocks += [.divider, .table(builder.facts)] }
        blocks = trimmed(blocks)
        guard !blocks.isEmpty else { return nil }
        return ReaderDocument(title: title ?? "", byline: metadata?.subtitle, siteName: metadata?.siteName, publishedAt: metadata?.meta.publishedAt,
                              url: url, blocks: blocks, language: language.map { String($0.prefix(2)) })
    }

    /// Drops headings left without content, such as a trailing "See also".
    private static func trimmed(_ blocks: [ReaderBlock]) -> [ReaderBlock] {
        var out: [ReaderBlock] = []
        for b in blocks {
            if case .heading(let level, _) = b {
                while case .heading(let previous, _)? = out.last, previous >= level { out.removeLast() }
            }
            if b == .divider, out.last == .divider || out.isEmpty { continue }
            out.append(b)
        }
        while let last = out.last {
            if case .heading = last { out.removeLast() } else if last == .divider { out.removeLast() } else { break }
        }
        return out
    }

    private static func bestNode(in root: HTMLNode) -> HTMLNode? {
        if let wiki = root.first(where: { $0.hasClass("mw-parser-output") }) { return wiki }
        var scores: [ObjectIdentifier: (HTMLNode, Double)] = [:]
        func add(_ node: HTMLNode?, _ value: Double) {
            guard let node, node.tag != "#root", node.tag != "html" else { return }
            let key = ObjectIdentifier(node)
            if let cur = scores[key] { scores[key] = (node, cur.1 + value); return }
            var base = 0.0
            let names = node.classAndID
            if isLikely(names) { base += 25 }
            if isUnlikely(names) { base -= 25 }
            if node.tag == "article" { base += 40 }
            if node.tag == "main" || node["role"] == "main" || node["itemprop"] == "articleBody" { base += 30 }
            if ["ul", "ol", "form", "aside", "header", "footer", "nav"].contains(node.tag) { base -= 30 }
            scores[key] = (node, base + value)
        }
        root.visit { node in
            if dropTags.contains(node.tag) || node.tag == "aside" { return false }
            if node.tag != "body", node.tag != "html", node.tag != "article", isClutter(node.classAndID) { return false }
            if node.tag == "p" || node.tag == "pre" || node.tag == "blockquote" {
                let text = node.innerText
                guard text.count >= 40 else { return true }
                var s = 1.0 + Double(text.filter { $0 == "," }.count) + min(Double(text.count) / 100, 4)
                s *= 1 - linkDensity(node, length: text.count)
                add(node.parent, s)
                add(node.parent?.parent, s / 2)
                add(node.parent?.parent?.parent, s / 4)
            }
            return true
        }
        // Hand written pages from before <p> was fashionable: text split by <br>.
        root.visit { node in
            if dropTags.contains(node.tag) { return false }
            let own = node.children.filter(\.isText).reduce(0) { $0 + $1.text.count }
            if own > 1200, node.children.count(where: { $0.tag == "br" }) >= 4 { add(node, Double(own) / 40) }
            return true
        }
        let best = scores.values.map { ($0.0, $0.1 * (1 - linkDensity($0.0, length: nil))) }.max { $0.1 < $1.1 }
        guard let best, best.1 > 18 else { return nil }
        // Paragraphs are often split across sibling sections: climb while the parent keeps up.
        var node = best.0
        while let p = node.parent, p.tag != "body", p.tag != "html", p.tag != "#root", let ps = scores[ObjectIdentifier(p)], ps.1 >= best.1 * 0.55 { node = p }
        return node
    }

    private static func linkDensity(_ node: HTMLNode, length: Int?) -> Double {
        let total = length ?? node.innerText.count
        guard total > 0 else { return 1 }
        let links = node.all("a").reduce(0) { $0 + $1.innerText.count }
        return min(Double(links) / Double(total), 1)
    }

    // MARK: Builder

    private struct Builder {
        let base: URL
        var facts: [[String]] = []
        var blocks: [ReaderBlock] = []
        var runs: [InlineRun] = []
        var seenImages = Set<String>()

        init(base: URL) { self.base = base }

        mutating func flush(as make: ([InlineRun]) -> ReaderBlock = { .paragraph($0) }) {
            let clean = Self.normalize(runs)
            runs = []
            guard !clean.isEmpty else { return }
            blocks.append(make(clean))
        }

        /// Collapses whitespace across run boundaries and merges equal styles.
        static func normalize(_ runs: [InlineRun]) -> [InlineRun] {
            var out: [InlineRun] = []
            var endsWithSpace = true
            for var run in runs {
                var text = ""
                for ch in run.text {
                    if ch == "\u{2028}" {
                        while text.last == " " { text.removeLast() }
                        text.append("\n"); endsWithSpace = true
                    } else if ch.isWhitespace, ch != "\u{00A0}" {
                        if !endsWithSpace { text.append(" "); endsWithSpace = true }
                    } else {
                        text.append(ch); endsWithSpace = false
                    }
                }
                guard !text.isEmpty else { continue }
                run.text = text
                if let last = out.last, last.sameStyle(as: run) { out[out.count - 1].text += text } else { out.append(run) }
            }
            while let last = out.last {
                let t = String(last.text.reversed().drop { $0.isWhitespace }.reversed())
                if t.isEmpty { out.removeLast() } else { out[out.count - 1].text = t; break }
            }
            return out
        }

        mutating func walk(_ node: HTMLNode, style: InlineRun) {
            if node.isText {
                var run = style
                run.text = node.text
                runs.append(run)
                return
            }
            if ReaderExtractor.dropTags.contains(node.tag) { return }
            if node["hidden"] != nil || node["aria-hidden"] == "true" && node.tag != "img" { return }
            if let s = node["style"], s.contains("display:none") || s.contains("display: none") { return }
            let names = node.classAndID
            if !names.trimmingCharacters(in: .whitespaces).isEmpty, !["article", "main", "body", "h1", "h2", "h3", "p", "img", "figure", "a", "span", "#root"].contains(node.tag),
               ReaderExtractor.isClutter(names) { return }

            func children(_ style: InlineRun) { for c in node.children { walk(c, style: style) } }

            switch node.tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                children(style)
                let level = Int(node.tag.dropFirst()) ?? 2
                flush { .heading(level: max(2, min(level, 4)), runs: $0) }
            case "p":
                flush()
                children(style)
                flush()
            case "br":
                // Two breaks in a row are a paragraph.
                if let last = runs.last(where: { !$0.text.allSatisfy { $0.isWhitespace && $0 != "\u{2028}" } }), last.text == "\u{2028}" { flush(); return }
                var run = style
                run.text = "\u{2028}"
                runs.append(run)
            case "hr":
                flush()
                blocks.append(.divider)
            case "blockquote":
                flush()
                var inner = Builder(base: base)
                for c in node.children { inner.walk(c, style: style) }
                inner.flush()
                for b in inner.blocks {
                    if case .paragraph(let r) = b { blocks.append(.quote(r)) } else { blocks.append(b) }
                }
            case "pre":
                flush()
                let text = node.textContent.trimmingCharacters(in: .newlines)
                let lang = (node.first("code")?["class"] ?? node["class"] ?? "").firstMatch(of: /lang(?:uage)?-(\w+)/).map { String($0.1) }
                if !text.isEmpty { blocks.append(.code(text, language: lang)) }
            case "ul", "ol":
                flush()
                var items: [ListEntry] = []
                collect(list: node, level: 0, style: style, into: &items)
                if !items.isEmpty { blocks.append(.list(items)) }
            case "dl":
                flush()
                for c in node.children where c.tag == "dt" || c.tag == "dd" {
                    var s = style
                    if c.tag == "dt" { s.bold = true }
                    walk(c, style: s)
                    flush()
                }
            case "table":
                flush()
                table(node)
            case "figure":
                flush()
                let caption = node.first("figcaption")?.innerText.nilIfBlank
                if let img = node.first("img") { image(img, caption: caption) }
                else if let pre = node.first("pre") { walk(pre, style: style) }
                else if let quote = node.first("blockquote") { walk(quote, style: style) }
                else if let frame = node.first("iframe") { walk(frame, style: style) }
                else if let t = node.first("table") { walk(t, style: style) }
                flush()
            case "img":
                let w = node["width"].flatMap { Double($0) } ?? 400, h = node["height"].flatMap { Double($0) } ?? 300
                if w < 90 || h < 60 { return } // icons, spacers, inline math
                flush()
                image(node, caption: nil)
            case "iframe", "embed":
                if let src = node["src"] ?? node["data-src"], let u = PageMetadataExtractor.absolute(src, base: base),
                   YouTube.videoID(in: u) != nil || u.host()?.contains("vimeo") == true {
                    flush()
                    blocks.append(.embed(url: u))
                }
            case "a":
                var s = style
                if let href = node["href"], !href.hasPrefix("#") { s.link = PageMetadataExtractor.absolute(href, base: base) }
                children(s)
            case "strong", "b": var s = style; s.bold = true; children(s)
            case "em", "i", "cite", "var", "dfn": var s = style; s.italic = true; children(s)
            case "code", "kbd", "samp", "tt": var s = style; s.code = true; children(s)
            case "del", "s", "strike": var s = style; s.strike = true; children(s)
            case "sup":
                // Reference markers like [12] interrupt reading.
                if node.innerText.firstMatch(of: /^\[.{1,12}\]$/) != nil || node.hasClass("reference") { return }
                var s = style; s.baseline = 1; children(s)
            case "sub": var s = style; s.baseline = -1; children(s)
            case "div", "section", "article", "main", "header", "body", "html", "details", "summary", "address", "center", "figcaption", "aside", "td", "li", "picture":
                if node.tag == "aside" { return }
                flush()
                children(style)
                flush()
            default:
                children(style)
            }
        }

        private mutating func collect(list node: HTMLNode, level: Int, style: InlineRun, into items: inout [ListEntry]) {
            var number = node["start"].flatMap { Int($0) } ?? 1
            for li in node.children where li.tag == "li" {
                var inner = Builder(base: base)
                var nested: [HTMLNode] = []
                for c in li.children {
                    if c.tag == "ul" || c.tag == "ol" { nested.append(c) } else {
                        inner.walk(c, style: style)
                    }
                }
                var lineRuns: [InlineRun] = []
                inner.flush()
                for b in inner.blocks {
                    switch b {
                    case .paragraph(let r), .quote(let r), .heading(_, let r):
                        if !lineRuns.isEmpty { lineRuns.append(InlineRun("\n")) }
                        lineRuns += r
                    case .image: blocks.append(b)
                    default: break
                    }
                }
                if !lineRuns.isEmpty {
                    items.append(ListEntry(level: min(level, 3), ordinal: node.tag == "ol" ? number : nil, runs: lineRuns))
                    number += 1
                }
                for n in nested { collect(list: n, level: level + 1, style: style, into: &items) }
            }
        }

        private mutating func table(_ node: HTMLNode) {
            var rows: [[String]] = []
            for tr in node.all("tr") {
                let cells = tr.children.filter { $0.tag == "td" || $0.tag == "th" }.map(\.innerText)
                if cells.contains(where: { !$0.isEmpty }) { rows.append(cells) }
            }
            let columns = rows.map(\.count).max() ?? 0
            if node.hasClass("infobox") || node.classAndID.contains("infobox") {
                // Fact boxes lend their picture to the opening and wait at the end as pairs.
                if let img = node.all("img").first(where: { ($0["width"].flatMap { Double($0) } ?? 0) >= 120 }) { image(img, caption: nil) }
                let pairs = rows.filter { $0.count == 2 && !$0[0].isEmpty && !$0[1].isEmpty && $0[1].count < 260 }
                if pairs.count >= 2, facts.isEmpty { facts = pairs }
                return
            }
            if columns <= 1 || rows.count == 1 {
                // Layout tables: read their contents as normal flow.
                for cell in node.all("td") { for c in cell.children { walk(c, style: InlineRun("")) }; flush() }
                return
            }
            blocks.append(.table(rows.prefix(80).map { row in row + Array(repeating: "", count: columns - row.count) }))
        }

        private mutating func image(_ node: HTMLNode, caption: String?) {
            var candidates: [String?] = [node["data-src"], node["data-original"], node["data-lazy-src"]]
            if let set = node["srcset"] ?? node["data-srcset"] { candidates.insert(Self.largest(inSrcset: set), at: 0) }
            candidates.append(node["src"])
            for c in candidates {
                guard let c, let u = PageMetadataExtractor.absolute(c, base: base), !u.absoluteString.contains(".svg"), seenImages.insert(u.path()).inserted else { continue }
                var aspect: Double?
                if let w = node["width"].flatMap({ Double($0) }), let h = node["height"].flatMap({ Double($0) }), h > 0 { aspect = w / h }
                blocks.append(.image(url: u, caption: caption ?? nil, aspect: aspect))
                return
            }
        }

        private static func largest(inSrcset set: String) -> String? {
            var best: (String, Double)?
            for part in set.components(separatedBy: ", ") {
                let bits = part.trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")).split(separator: " ")
                guard let u = bits.first else { continue }
                let size = bits.count > 1 ? Double(bits[1].dropLast()) ?? 1 : 1
                if size <= 1800, best == nil || size > best!.1 { best = (String(u), size) }
            }
            return best?.0
        }
    }
}
