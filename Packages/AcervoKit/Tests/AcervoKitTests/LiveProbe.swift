import Foundation
import Testing
@testable import AcervoKit

/// Hits the real web. Run with `ACERVO_LIVE=1 swift test --filter LiveProbe`.
@Suite("LiveProbe", .enabled(if: ProcessInfo.processInfo.environment["ACERVO_LIVE"] != nil))
struct LiveProbe {
    @Test(arguments: (ProcessInfo.processInfo.environment["ACERVO_URLS"] ?? "").split(separator: " ").map(String.init))
    func fetch(_ address: String) async {
        let m = await MetadataService.shared.fetch(URL(string: address)!)
        print("""
        ── \(address)
           kind=\(m.kind?.rawValue ?? "nil") title=\(m.title ?? "nil") | \(m.subtitle ?? "-") | \(m.siteName ?? "-")
           cover=\(m.coverURL?.absoluteString.prefix(120) ?? "nil") aspect=\(m.coverAspect ?? 0)
           price=\(m.meta.price ?? "-") year=\(m.meta.year ?? 0) dur=\(m.meta.durationText ?? "-") rating=\(m.meta.ratingText ?? "-") audio=\(m.meta.audioURL != nil) embed=\(m.meta.embed ?? "-") stars=\(m.meta.stars ?? 0)
           article=\(m.article.map { "\($0.wordCount)w \($0.blocks.count)b" } ?? "-") tags=\(m.tags) og=\(m.meta.openGraph?.count ?? 0)
           handle=\(m.meta.handle ?? "-") date=\(m.meta.publishedAt?.formatted(.iso8601) ?? "-") avatar=\(m.meta.avatarURL?.prefix(90) ?? "-")
           excerpt=\((m.excerpt ?? m.body ?? "-").prefix(140))
        """)
    }

    @Test(arguments: (ProcessInfo.processInfo.environment["ACERVO_FEEDS"] ?? "").split(separator: " ").map(String.init))
    func feeds(_ input: String) async {
        do {
            for f in try await FeedFinder().find(input) { print("── feed \(input) → \(f.title) [\(f.kind.rawValue)] \(f.entryCount) \(f.url) | \(f.latest.first ?? "")") }
        } catch { print("── feed \(input) → \(error)") }
    }
}
