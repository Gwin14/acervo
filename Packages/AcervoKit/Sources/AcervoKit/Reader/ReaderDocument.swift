import Foundation

/// An article reduced to what matters, drawn with native text and images.
public struct ReaderDocument: Codable, Sendable, Hashable {
    public var title: String
    public var byline: String?
    public var siteName: String?
    public var publishedAt: Date?
    public var url: URL?
    public var blocks: [ReaderBlock]
    public var language: String?

    public init(title: String, byline: String? = nil, siteName: String? = nil, publishedAt: Date? = nil, url: URL? = nil, blocks: [ReaderBlock], language: String? = nil) {
        self.title = title
        self.byline = byline
        self.siteName = siteName
        self.publishedAt = publishedAt
        self.url = url
        self.blocks = blocks
        self.language = language
    }

    public var plainText: String { blocks.compactMap(\.plainText).joined(separator: "\n\n") }
    public var wordCount: Int { blocks.reduce(0) { $0 + ($1.plainText?.split(whereSeparator: \.isWhitespace).count ?? 0) } }
    public var readingMinutes: Int { max(1, Int((Double(wordCount) / 220).rounded())) }
}

public struct InlineRun: Codable, Sendable, Hashable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    public var strike = false
    /// 1 superscript, -1 subscript.
    public var baseline = 0
    public var link: URL?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, link: URL? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.code = code
        self.link = link
    }

    func sameStyle(as o: InlineRun) -> Bool {
        bold == o.bold && italic == o.italic && code == o.code && strike == o.strike && baseline == o.baseline && link == o.link
    }
}

public struct ListEntry: Codable, Sendable, Hashable {
    public var level: Int
    public var ordinal: Int?
    public var runs: [InlineRun]
}

public enum ReaderBlock: Codable, Sendable, Hashable {
    case heading(level: Int, runs: [InlineRun])
    case paragraph([InlineRun])
    case quote([InlineRun])
    case list([ListEntry])
    case code(String, language: String?)
    case image(url: URL, caption: String?, aspect: Double?)
    case table([[String]])
    case embed(url: URL)
    case divider

    public var plainText: String? {
        switch self {
        case .heading(_, let r), .paragraph(let r), .quote(let r): r.map(\.text).joined()
        case .list(let items): items.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
        case .code(let s, _): s
        case .table(let rows): rows.map { $0.joined(separator: "  ") }.joined(separator: "\n")
        case .image, .embed, .divider: nil
        }
    }
}
