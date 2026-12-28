import Foundation

public enum URLNormalizer {
    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "igsh", "igshid", "si", "feature", "ref_src", "ref_url", "mc_cid",
        "mc_eid", "yclid", "_hsenc", "_hsmi", "mkt_tok", "spm", "cmpid", "ocid", "ncid", "sr_share", "share_id",
        "wt_mc", "s_cid", "vero_id", "oly_enc_id", "oly_anon_id", "__twitter_impression", "guccounter", "guce_referrer",
        "guce_referrer_sig", "smid", "smtyp", "xmt", "rdt", "pp",
    ]

    /// Removes trackers and rewrites short forms, keeping the link working.
    public static func clean(_ url: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        c.scheme = c.scheme?.lowercased()
        c.host = c.host?.lowercased()
        let host = c.host ?? ""

        if host == "youtu.be" {
            let id = String(c.path.dropFirst())
            let time = c.queryItems?.first { $0.name == "t" }?.value
            c.host = "www.youtube.com"
            c.path = "/watch"
            c.queryItems = [URLQueryItem(name: "v", value: id)] + (time.map { [URLQueryItem(name: "t", value: $0)] } ?? [])
        } else if host == "m.youtube.com" {
            c.host = "www.youtube.com"
        } else if host == "mobile.twitter.com" || host == "twitter.com" || host == "www.twitter.com" {
            c.host = "x.com"
        } else if host.contains("amazon."), let asin = asin(in: url) {
            c.path = "/dp/\(asin)"
            c.queryItems = nil
        }

        if let items = c.queryItems {
            let kept = items.filter { item in
                let n = item.name.lowercased()
                return !n.hasPrefix("utm_") && !trackingParameters.contains(n) && !(n == "uo" && host.hasSuffix("apple.com"))
            }
            c.queryItems = kept.isEmpty ? nil : kept
        }
        // Text fragments and empty anchors add noise; real anchors stay.
        if let f = c.fragment, f.isEmpty || f.contains(":~:") { c.fragment = nil }
        return c.url ?? url
    }

    /// Comparison key: two links to the same page produce the same key.
    public static func key(for url: URL) -> String {
        let u = clean(url)
        guard let c = URLComponents(url: u, resolvingAgainstBaseURL: true) else { return u.absoluteString }
        var host = c.host ?? ""
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        var path = c.path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if path == "/" { path = "" }
        let query = (c.queryItems ?? []).sorted { $0.name < $1.name }.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        return host + path + (query.isEmpty ? "" : "?" + query)
    }

    public static func displayHost(_ url: URL) -> String {
        var host = url.host()?.lowercased() ?? ""
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        return host
    }

    public static func asin(in url: URL) -> String? {
        let parts = url.pathComponents
        for (i, p) in parts.enumerated() where ["dp", "product", "ASIN"].contains(p) && i + 1 < parts.count {
            let candidate = parts[i + 1].uppercased()
            if candidate.count == 10, candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { return candidate }
        }
        return nil
    }

    /// Finds the first web link inside arbitrary text.
    public static func firstURL(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        for match in detector.matches(in: trimmed, range: range) {
            if let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                // The detector assumes http for bare domains; the web moved on.
                if scheme == "http", let r = Range(match.range, in: trimmed), !trimmed[r].lowercased().hasPrefix("http"),
                   var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                    c.scheme = "https"
                    return c.url ?? url
                }
                return url
            }
        }
        return nil
    }

    /// True when the whole text is a single link.
    public static func isOnlyURL(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: \.isWhitespace) else { return false }
        return firstURL(in: t) != nil
    }

    public static func allURLs(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }
}
