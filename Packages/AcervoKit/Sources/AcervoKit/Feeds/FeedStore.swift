import Foundation
import SwiftData

public struct FeedJob: Sendable { var id: UUID; var url: URL; var etag: String?; var lastModified: String? }

extension Library {
    public func feeds() -> [Feed] { (try? context.fetch(FetchDescriptor<Feed>(sortBy: [SortDescriptor(\.title)]))) ?? [] }

    @discardableResult
    public func follow(_ found: DiscoveredFeed) -> Feed {
        let address = found.url.absoluteString
        if let old = try? context.fetch(FetchDescriptor<Feed>(predicate: #Predicate { $0.urlString == address })).first { return old }
        let f = Feed(url: found.url, title: found.title, kind: found.kind)
        f.detail = found.detail
        f.iconURLString = found.iconURL?.absoluteString
        f.siteURLString = found.siteURL?.absoluteString
        context.insert(f)
        try? context.save()
        onLocalChange?()
        Task { await refresh([f]) }
        return f
    }

    public func unfollow(_ feed: Feed) {
        let id = feed.id
        try? context.delete(model: FeedEntry.self, where: #Predicate { $0.feedID == id })
        context.delete(feed)
        try? context.save()
        onDelete?([.init(name: id.uuidString, type: "Feed", zoneKey: "")])
    }

    /// Conditional requests keep refreshes cheap. Returns how many entries are new.
    @discardableResult
    public func refresh(_ feeds: [Feed]? = nil) async -> Int {
        let jobs = (feeds ?? self.feeds()).compactMap { f in f.url.map { FeedJob(id: f.id, url: $0, etag: f.etag, lastModified: f.lastModified) } }
        var added = 0
        await withTaskGroup(of: (UUID, Result<(ParsedFeed, String?, String?)?, any Error>).self) { group in
            var it = jobs.makeIterator()
            func next() {
                guard let job = it.next() else { return }
                group.addTask {
                    do {
                        var headers: [String: String] = [:]
                        if let e = job.etag { headers["If-None-Match"] = e }
                        if let m = job.lastModified { headers["If-Modified-Since"] = m }
                        let r = try await HTTPClient.shared.get(job.url, accept: "application/rss+xml, application/atom+xml, application/feed+json, */*;q=0.5", headers: headers)
                        if r.status == 304 { return (job.id, .success(nil)) }
                        guard r.status == 200 else { throw HTTPError.status(r.status) }
                        return (job.id, .success((try FeedParser.parse(r.data, url: r.url), r.headers["etag"], r.headers["last-modified"])))
                    } catch { return (job.id, .failure(error)) }
                }
            }
            for _ in 0..<6 { next() }
            for await (id, result) in group {
                added += absorb(result, into: id)
                next()
            }
        }
        try? context.save()
        return added
    }

    private func absorb(_ result: Result<(ParsedFeed, String?, String?)?, any Error>, into id: UUID) -> Int {
        guard let feed = try? context.fetch(FetchDescriptor<Feed>(predicate: #Predicate { $0.id == id })).first else { return 0 }
        switch result {
        case .failure(let error):
            feed.lastError = error.localizedDescription
            return 0
        case .success(nil):
            feed.lastError = nil
            feed.fetchedAt = .now
            return 0
        case .success(let value?):
            let (parsed, etag, modified) = value
            let isFirst = feed.fetchedAt == nil
            feed.lastError = nil
            feed.fetchedAt = .now
            feed.etag = etag
            feed.lastModified = modified
            if feed.title.isEmpty { feed.title = parsed.title }
            if feed.siteURLString == nil { feed.siteURLString = parsed.siteURL?.absoluteString }
            if feed.iconURLString == nil { feed.iconURLString = parsed.iconURL?.absoluteString }
            if isFirst { feed.kind = parsed.kind }
            let known = Set(((try? context.fetch(FetchDescriptor<FeedEntry>(predicate: #Predicate { $0.feedID == id }))) ?? []).map(\.key))
            var added = 0
            for (n, e) in parsed.entries.prefix(120).enumerated() where !known.contains(FeedEntry.key(feedID: id, guid: e.guid)) {
                let entry = FeedEntry(feedID: id, parsed: e)
                // A new subscription should not greet the person with 100 unread entries.
                if isFirst, n >= 5 { entry.isRead = true }
                context.insert(entry)
                added += 1
            }
            return added
        }
    }

    /// Keeps the database small: old, read and unsaved entries leave.
    public func pruneEntries(olderThanDays days: Int = 120) {
        let limit = Date.now.addingTimeInterval(-Double(days) * 86_400)
        try? context.delete(model: FeedEntry.self, where: #Predicate { $0.publishedAt < limit && $0.isRead && $0.savedItemID == nil })
        try? context.save()
    }

    @discardableResult
    public func save(_ entry: FeedEntry) -> Item? {
        guard let url = entry.url ?? entry.audioURL else { return nil }
        let item = save(Capture(url: url, title: entry.title))
        if let item, let audio = entry.audioURLString {
            var m = item.meta
            m.audioURL = audio
            m.audioIsPreview = false
            m.durationSeconds = entry.durationSeconds > 0 ? entry.durationSeconds : nil
            item.meta = m
            item.kind = .podcast
            item.kindIsManual = true
        }
        entry.savedItemID = item?.id
        try? context.save()
        return item
    }
}
