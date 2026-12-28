import Foundation

/// Everything learned about a link. Merged from providers and page tags.
public struct LinkMetadata: Sendable, Hashable {
    public var url: URL
    public var kind: ItemKind?
    public var title: String?
    public var subtitle: String?
    public var excerpt: String?
    public var body: String?
    public var siteName: String?
    public var coverURL: URL?
    /// Width divided by height, when the source tells us.
    public var coverAspect: Double?
    public var iconURL: URL?
    public var tags: [String] = []
    public var meta = ItemMeta()
    public var article: ReaderDocument?

    public init(url: URL) { self.url = url }

    public mutating func fill(from other: LinkMetadata) {
        kind = kind ?? other.kind
        title = title ?? other.title
        subtitle = subtitle ?? other.subtitle
        excerpt = excerpt ?? other.excerpt
        body = body ?? other.body
        siteName = siteName ?? other.siteName
        if coverURL == nil { coverURL = other.coverURL; coverAspect = coverAspect ?? other.coverAspect }
        iconURL = iconURL ?? other.iconURL
        tags += other.tags.filter { !tags.contains($0) }
        meta.fill(from: other.meta)
        article = article ?? other.article
    }

    /// Nothing worth showing came back: a wall, an error page or an app shell.
    public var isThin: Bool {
        let t = (title ?? "").folded
        if t.isEmpty { return true }
        if coverURL == nil, (excerpt ?? "").isEmpty, article == nil, body == nil {
            return Self.wallTitles.contains { t.contains($0) } || t == URLNormalizer.displayHost(url)
        }
        return false
    }

    /// "a-view-of-mountains-x1" becomes "A view of mountains".
    static func title(fromSlugOf url: URL) -> String? {
        guard let slug = url.pathComponents.last(where: { $0.count > 3 && $0 != "/" })?.removingPercentEncoding else { return nil }
        let base = slug.split(separator: ".").first.map(String.init) ?? slug
        let words = base.split(whereSeparator: { "-_+ ".contains($0) }).filter { w in !(w.contains(where: \.isNumber) && w.contains(where: \.isLetter)) }
        guard words.count >= 2 else { return nil }
        let text = words.joined(separator: " ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static let wallTitles = ["just a moment", "attention required", "access denied", "robot", "captcha", "403", "are you human", "verifying", "um momento", "enable javascript", "nao encontrada", "not found", "404", "page unavailable", "verificacao humana", "human verification", "verificacao de seguranca", "security check", "checking your browser", "ddos-guard", "please wait"]
}
