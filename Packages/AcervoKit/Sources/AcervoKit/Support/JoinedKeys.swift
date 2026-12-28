import Foundation

/// Membership lists are stored as `|a|b|` so SwiftData predicates can answer
/// "contains" with an indexed string search and records sync as plain text.
public enum JoinedKeys {
    public static func split(_ joined: String) -> [String] {
        joined.split(separator: "|").map(String.init)
    }

    public static func join(_ values: some Sequence<String>) -> String {
        var seen = Set<String>()
        let clean = values
            .map { $0.replacingOccurrences(of: "|", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return clean.isEmpty ? "" : "|" + clean.joined(separator: "|") + "|"
    }

    public static func token(_ value: String) -> String { "|\(value)|" }
}

extension String {
    /// Lowercased, accent free text used for search and comparisons.
    public var folded: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .init(identifier: "en_US"))
    }

    public var collapsedWhitespace: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public var nilIfBlank: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// Tags are short, lowercase and never carry a leading hash.
    public var asTag: String {
        trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines).union(.init(charactersIn: ".,;:\"'")))
            .lowercased()
            .collapsedWhitespace
    }

    public func truncated(to limit: Int) -> String {
        guard count > limit else { return self }
        let cut = prefix(limit)
        if let space = cut.lastIndex(where: \.isWhitespace), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            return cut[..<space].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return cut + "…"
    }
}
