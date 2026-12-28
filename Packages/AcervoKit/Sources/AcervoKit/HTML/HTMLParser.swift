import Foundation

public enum HTMLParser {
    private static let void: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
    private static let raw: Set<String> = ["script", "style", "textarea", "title", "noscript", "xmp"]
    private static let closesParagraph: Set<String> = [
        "address", "article", "aside", "blockquote", "details", "div", "dl", "fieldset", "figure", "footer", "form",
        "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "main", "nav", "ol", "p", "pre", "section", "table", "ul",
    ]

    public static func parse(_ html: String) -> HTMLNode {
        var html = html
        return html.withUTF8 { parse(bytes: $0) }
    }

    private static func parse(bytes: UnsafeBufferPointer<UInt8>) -> HTMLNode {
        let root = HTMLNode(tag: "#root")
        var stack: [HTMLNode] = [root]
        let n = bytes.count
        var i = 0

        func string(_ a: Int, _ b: Int) -> String {
            a < b ? String(decoding: UnsafeBufferPointer(rebasing: bytes[a..<b]), as: UTF8.self) : ""
        }
        func isNameByte(_ c: UInt8) -> Bool {
            (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x3A || c == 0x5F
        }
        func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C }
        func isLetter(_ c: UInt8) -> Bool { (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) }
        func find(_ byte: UInt8, from: Int) -> Int {
            var j = from
            while j < n, bytes[j] != byte { j += 1 }
            return j
        }
        func appendText(_ a: Int, _ b: Int, decode: Bool = true) {
            guard a < b else { return }
            let s = string(a, b)
            stack[stack.count - 1].append(HTMLNode(text: decode ? HTMLEntities.decode(s) : s))
        }
        /// Pops up to and including the nearest open `tag`, stopping at `barriers`.
        func close(_ tag: String, barriers: Set<String> = []) {
            var j = stack.count - 1
            while j > 0 {
                if stack[j].tag == tag { stack.removeSubrange(j...); return }
                if barriers.contains(stack[j].tag) { return }
                j -= 1
            }
        }

        while i < n {
            if bytes[i] != 0x3C {
                let end = find(0x3C, from: i)
                appendText(i, end)
                i = end
                continue
            }
            guard i + 1 < n else { appendText(i, n); break }
            let c = bytes[i + 1]

            if c == 0x21 || c == 0x3F { // <! or <?
                if i + 3 < n, bytes[i + 2] == 0x2D, bytes[i + 3] == 0x2D {
                    var j = i + 4
                    while j + 2 < n, !(bytes[j] == 0x2D && bytes[j + 1] == 0x2D && bytes[j + 2] == 0x3E) { j += 1 }
                    i = min(j + 3, n)
                } else {
                    i = min(find(0x3E, from: i) + 1, n)
                }
                continue
            }

            if c == 0x2F { // </name>
                var j = i + 2
                let start = j
                while j < n, isNameByte(bytes[j]) { j += 1 }
                let name = string(start, j).lowercased()
                i = min(find(0x3E, from: j) + 1, n)
                if name == "p", !stack.contains(where: { $0.tag == "p" }) { continue }
                if !name.isEmpty { close(name, barriers: name == "td" || name == "th" || name == "tr" ? [] : ["td", "th"]) }
                continue
            }

            guard isLetter(c) else { appendText(i, i + 1); i += 1; continue }

            // <name attr="value">
            var j = i + 1
            let nameStart = j
            while j < n, isNameByte(bytes[j]) { j += 1 }
            let name = string(nameStart, j).lowercased()
            var attributes: [String: String] = [:]
            var selfClosing = false
            attributeLoop: while j < n {
                while j < n, isSpace(bytes[j]) { j += 1 }
                guard j < n else { break }
                if bytes[j] == 0x3E { j += 1; break attributeLoop }
                if bytes[j] == 0x2F { selfClosing = true; j += 1; continue }
                let aStart = j
                while j < n, !isSpace(bytes[j]), bytes[j] != 0x3D, bytes[j] != 0x3E, bytes[j] != 0x2F { j += 1 }
                if j == aStart { j += 1; continue }
                let key = string(aStart, j).lowercased()
                while j < n, isSpace(bytes[j]) { j += 1 }
                var value = ""
                if j < n, bytes[j] == 0x3D {
                    j += 1
                    while j < n, isSpace(bytes[j]) { j += 1 }
                    if j < n, bytes[j] == 0x22 || bytes[j] == 0x27 {
                        let q = bytes[j]
                        let vStart = j + 1
                        j = find(q, from: vStart)
                        value = string(vStart, j)
                        j = min(j + 1, n)
                    } else {
                        let vStart = j
                        while j < n, !isSpace(bytes[j]), bytes[j] != 0x3E { j += 1 }
                        value = string(vStart, j)
                    }
                }
                selfClosing = false
                if attributes[key] == nil { attributes[key] = HTMLEntities.decode(value) }
            }
            i = j

            // Implied end tags.
            if closesParagraph.contains(name), stack.last?.tag == "p" { stack.removeLast() }
            switch name {
            case "li": close("li", barriers: ["ul", "ol", "menu"])
            case "dt", "dd": close("dt", barriers: ["dl"]); close("dd", barriers: ["dl"])
            case "tr": close("tr", barriers: ["table"])
            case "td", "th": close("td", barriers: ["tr", "table"]); close("th", barriers: ["tr", "table"])
            case "option": close("option", barriers: ["select"])
            case "tbody", "tfoot", "thead":
                for t in ["thead", "tbody", "tfoot"] { close(t, barriers: ["table"]) }
            default: break
            }

            let node = HTMLNode(tag: name, attributes: attributes)
            stack[stack.count - 1].append(node)
            if void.contains(name) || (selfClosing && name != "script" && name != "div" && name != "p" && name != "span" && name != "a") { continue }

            if raw.contains(name) {
                // Skip to the matching end tag without interpreting the contents.
                let needle = Array(("</" + name).utf8)
                var k = i
                search: while k + needle.count <= n {
                    if bytes[k] == 0x3C {
                        var m = 0
                        while m < needle.count {
                            let b = bytes[k + m]
                            let lower = b >= 0x41 && b <= 0x5A ? b + 0x20 : b
                            if lower != needle[m] { break }
                            m += 1
                        }
                        if m == needle.count { break search }
                    }
                    k += 1
                }
                let end = k + needle.count <= n ? k : n
                let content = string(i, end)
                node.append(HTMLNode(text: name == "title" || name == "textarea" ? HTMLEntities.decode(content) : content))
                i = end < n ? min(find(0x3E, from: end) + 1, n) : n
                continue
            }
            if stack.count < 400 { stack.append(node) }
        }
        return root
    }
}

public enum HTMLEntities {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "copy": "©", "reg": "®", "trade": "™",
        "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„",
        "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›", "bull": "•", "middot": "·", "deg": "°", "plusmn": "±", "times": "×",
        "divide": "÷", "frac12": "½", "frac14": "¼", "frac34": "¾", "sup1": "¹", "sup2": "²", "sup3": "³", "ordf": "ª", "ordm": "º",
        "sect": "§", "para": "¶", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "curren": "¤", "iexcl": "¡", "iquest": "¿",
        "aacute": "á", "Aacute": "Á", "agrave": "à", "Agrave": "À", "acirc": "â", "Acirc": "Â", "atilde": "ã", "Atilde": "Ã", "auml": "ä", "Auml": "Ä",
        "aring": "å", "Aring": "Å", "aelig": "æ", "AElig": "Æ", "ccedil": "ç", "Ccedil": "Ç", "eacute": "é", "Eacute": "É", "egrave": "è", "Egrave": "È",
        "ecirc": "ê", "Ecirc": "Ê", "euml": "ë", "Euml": "Ë", "iacute": "í", "Iacute": "Í", "igrave": "ì", "Igrave": "Ì", "icirc": "î", "Icirc": "Î",
        "iuml": "ï", "Iuml": "Ï", "ntilde": "ñ", "Ntilde": "Ñ", "oacute": "ó", "Oacute": "Ó", "ograve": "ò", "Ograve": "Ò", "ocirc": "ô", "Ocirc": "Ô",
        "otilde": "õ", "Otilde": "Õ", "ouml": "ö", "Ouml": "Ö", "oslash": "ø", "Oslash": "Ø", "uacute": "ú", "Uacute": "Ú", "ugrave": "ù", "Ugrave": "Ù",
        "ucirc": "û", "Ucirc": "Û", "uuml": "ü", "Uuml": "Ü", "yacute": "ý", "yuml": "ÿ", "szlig": "ß", "eth": "ð", "thorn": "þ",
        "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "harr": "↔", "rArr": "⇒", "infin": "∞", "ne": "≠", "le": "≤", "ge": "≥", "asymp": "≈",
        "minus": "−", "radic": "√", "sum": "∑", "prod": "∏", "int": "∫", "part": "∂", "pi": "π", "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
        "epsilon": "ε", "lambda": "λ", "mu": "μ", "sigma": "σ", "theta": "θ", "omega": "ω", "Delta": "Δ", "Omega": "Ω", "Sigma": "Σ",
        "hearts": "♥", "check": "✓", "star": "☆", "dagger": "†", "Dagger": "‡", "permil": "‰", "prime": "′", "Prime": "″",
        "zwj": "\u{200D}", "zwnj": "\u{200C}", "thinsp": "\u{2009}", "ensp": "\u{2002}", "emsp": "\u{2003}", "shy": "", "lrm": "", "rlm": "", "NewLine": "\n", "Tab": "\t",
        "lbrace": "{", "rbrace": "}", "lbrack": "[", "rbrack": "]", "lpar": "(", "rpar": ")", "sol": "/", "colon": ":", "comma": ",", "period": ".", "num": "#", "dollar": "$", "percnt": "%", "ast": "*", "plus": "+", "equals": "=", "quest": "?", "excl": "!", "commat": "@", "lowbar": "_", "grave": "`", "vert": "|",
    ]

    public static func decode(_ s: String) -> String {
        guard s.utf8.contains(0x26) else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var rest = s[...]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest.index(after: amp)
            let window = rest[after...].prefix(12)
            if let semi = window.firstIndex(of: ";") {
                let body = rest[after..<semi]
                if let decoded = resolve(body) {
                    out += decoded
                    rest = rest[rest.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = rest[after...]
        }
        out += rest
        return out
    }

    private static func resolve(_ body: Substring) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        return named[String(body)]
    }
}
