import Foundation
import Observation
import SwiftData

/// The one place that changes the library. Views read with `@Query` and ask
/// this object to act; it keeps search text, sync flags and snapshots honest.
@MainActor
@Observable
public final class Library {
    public let container: ModelContainer
    public var context: ModelContext { container.mainContext }

    /// Items whose metadata is being fetched right now.
    public private(set) var working: Set<UUID> = []
    /// Last saved item, observed by the UI to play the arrival animation.
    public private(set) var lastArrival: Arrival?

    public struct Arrival: Equatable, Sendable {
        public var id: UUID
        public var kind: ItemKind
        public var wasDuplicate: Bool
        public var date: Date
    }

    /// Hooks filled by the app so the package stays free of UI and CloudKit policy.
    @ObservationIgnored public var onLocalChange: (@MainActor () -> Void)?
    @ObservationIgnored public var onEnriched: (@MainActor (Item) -> Void)?
    @ObservationIgnored public var onDelete: (@MainActor ([DeletedRecord]) -> Void)?

    public struct DeletedRecord: Codable, Sendable, Hashable {
        public var name: String
        public var type: String
        public var zoneKey: String
        public init(name: String, type: String, zoneKey: String) { self.name = name; self.type = type; self.zoneKey = zoneKey }
    }

    private let service: MetadataService
    private var keepsTitle: Set<UUID> = []
    @ObservationIgnored private var queue: [(UUID, String?)] = []
    @ObservationIgnored private var active = 0
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([Item.self, ItemCollection.self, Feed.self, FeedEntry.self])
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(schema: schema, url: AppGroup.storeURL, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: config)
    }

    public init(container: ModelContainer, service: MetadataService = .shared) {
        self.container = container
        self.service = service
        container.mainContext.autosaveEnabled = true
    }

    // MARK: Lookup

    public func item(_ id: UUID) -> Item? {
        var d = FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public func collection(_ id: UUID) -> ItemCollection? {
        var d = FetchDescriptor<ItemCollection>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public func existing(_ url: URL) -> Item? {
        let key = URLNormalizer.key(for: url)
        var d = FetchDescriptor<Item>(predicate: #Predicate { $0.normalizedURL == key && $0.deletedAt == nil })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    public func collections() -> [ItemCollection] {
        (try? context.fetch(FetchDescriptor<ItemCollection>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))) ?? []
    }

    public var itemCount: Int { (try? context.fetchCount(FetchDescriptor<Item>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0 }

    /// Nothing saved, organized or followed yet.
    public var isBare: Bool {
        itemCount == 0 && ((try? context.fetchCount(FetchDescriptor<ItemCollection>())) ?? 0) == 0 && ((try? context.fetchCount(FetchDescriptor<Feed>())) ?? 0) == 0
    }

    public func allItems(includingTrash: Bool = false) -> [Item] {
        let d = includingTrash ? FetchDescriptor<Item>() : FetchDescriptor<Item>(predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(d)) ?? []
    }

    /// Tags by how often they are used.
    public func tagCounts() -> [(tag: String, count: Int)] {
        var d = FetchDescriptor<Item>(predicate: #Predicate { $0.deletedAt == nil && $0.tagsJoined != "" })
        d.propertiesToFetch = [\.tagsJoined]
        var counts: [String: Int] = [:]
        for item in (try? context.fetch(d)) ?? [] { for t in item.tags { counts[t, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
    }

    // MARK: Saving

    /// Saves at once and learns about the link afterwards. Saving never waits for the network.
    @discardableResult
    public func save(_ capture: Capture, image: Data? = nil) -> Item? {
        guard !capture.isEmpty || image != nil else { return nil }

        if let url = capture.url, let old = existing(url) {
            // Saving twice brings the item back to the top instead of duplicating it.
            old.createdAt = capture.createdAt
            old.isArchived = false
            old.add(tags: capture.tags)
            if let c = capture.collectionID, !old.collectionIDs.contains(c), let shelf = collection(c) { place(old, in: shelf) }
            if let r = capture.remark?.nilIfBlank { old.remark = old.remark.isEmpty ? r : old.remark + "\n\n" + r }
            if capture.isLater { old.isLater = true }
            commit(old)
            lastArrival = Arrival(id: old.id, kind: old.kind, wasDuplicate: true, date: .now)
            return old
        }

        let item: Item
        if let url = capture.url {
            let guess = service.guess(url)
            item = Item(id: capture.id, url: guess.url, kind: guess.kind ?? .link, title: capture.title.map { MetadataService.tidy($0, site: nil, url: guess.url) } ?? "", createdAt: capture.createdAt)
            item.meta = guess.meta
            item.coverURLString = guess.coverURL?.absoluteString
            item.coverAspect = guess.coverAspect ?? 0
        } else if let image {
            item = Item(id: capture.id, kind: .image, title: capture.title ?? "", createdAt: capture.createdAt)
            item.ownsCover = true
            store(cover: image, on: item)
        } else {
            let text = capture.text ?? ""
            let kind = KindResolver.kind(forText: text)
            item = Item(id: capture.id, kind: kind, title: "", body: text, createdAt: capture.createdAt)
            Self.splitTitle(item)
        }
        if let s = capture.selection?.nilIfBlank { item.highlights = [Highlight(text: s, blockIndex: -1)] }
        item.remark = capture.remark ?? ""
        item.isLater = capture.isLater
        item.tags = capture.tags
        if let c = capture.collectionID, let shelf = collection(c) { place(item, in: shelf) }
        item.refreshSearchText()
        context.insert(item)
        commit(item)
        lastArrival = Arrival(id: item.id, kind: item.kind, wasDuplicate: false, date: .now)
        if capture.url != nil { enrich(item, html: capture.html) } else { onEnriched?(item) }
        return item
    }

    /// Something picked from a catalog arrives knowing what it is.
    @discardableResult
    public func save(_ entry: CatalogEntry, cover: Data? = nil, to shelf: UUID? = nil, isLater: Bool = false) -> Item {
        let f = entry.found
        if let id = matches([entry])[entry.id], let old = item(id) {
            if let shelf, !old.collectionIDs.contains(shelf), let c = collection(shelf) { place(old, in: c) }
            if isLater { old.isLater = true }
            old.isArchived = false
            commit(old)
            lastArrival = Arrival(id: old.id, kind: old.kind, wasDuplicate: true, date: .now)
            return old
        }
        let item = Item(url: f.url, kind: entry.catalog.kind, title: entry.title)
        item.kindIsManual = true
        item.subtitle = f.subtitle ?? ""
        item.excerpt = f.excerpt ?? ""
        item.siteName = f.siteName ?? ""
        item.iconURLString = f.iconURL?.absoluteString
        item.coverURLString = f.coverURL?.absoluteString
        item.coverAspect = f.coverAspect ?? 0
        item.meta = f.meta
        item.isLater = isLater
        // The picture already on screen goes along; the sharp one replaces it in a moment.
        if let cover { store(cover: cover, on: item) }
        if let c = shelf.flatMap(collection) { place(item, in: c) }
        item.refreshSearchText()
        context.insert(item)
        commit(item)
        lastArrival = Arrival(id: item.id, kind: item.kind, wasDuplicate: false, date: .now)
        enrich(item)
        return item
    }

    /// Which of these are already in the library, even when they came from another shop.
    public func matches(_ entries: [CatalogEntry]) -> [UUID: UUID] {
        let kinds = Set(entries.map(\.catalog.kind.rawValue))
        var shelf: [String: UUID] = [:]
        for k in kinds {
            let d = FetchDescriptor<Item>(predicate: #Predicate { $0.kindRaw == k && $0.deletedAt == nil })
            for i in (try? context.fetch(d)) ?? [] {
                if let u = i.normalizedURL { shelf[u] = i.id }
                for key in CatalogEntry.titleKeys(kind: i.kind, title: i.title, subtitle: i.subtitle, meta: i.meta) where shelf[key] == nil { shelf[key] = i.id }
            }
        }
        return entries.reduce(into: [:]) { out, e in out[e.id] = e.shelfKeys.lazy.compactMap { shelf[$0] }.first }
    }

    /// Pulls in everything the extensions left behind.
    @discardableResult
    public func drainInbox() -> Int {
        let pending = Inbox.pending()
        var touched: Set<UUID> = [], created: Set<UUID> = []
        for capture in pending {
            if let known = item(capture.id) { amend(known, with: capture) } else if let saved = save(capture, image: Inbox.image(for: capture)) {
                touched.insert(saved.id)
                if saved.id == capture.id { created.insert(saved.id) }
            }
            Inbox.remove(capture)
        }
        // The same page shared twice in a row is still one new item.
        if let a = lastArrival, a.wasDuplicate, created.contains(a.id) { lastArrival = Arrival(id: a.id, kind: a.kind, wasDuplicate: false, date: a.date) }
        return touched.count
    }

    /// The share sheet saves first and asks later, so details can arrive after the item.
    private func amend(_ item: Item, with capture: Capture) {
        if let c = capture.collectionID, !item.collectionIDs.contains(c), let shelf = collection(c) { place(item, in: shelf) }
        if let r = capture.remark?.nilIfBlank { item.remark = r }
        if capture.isLater { item.isLater = true }
        item.add(tags: capture.tags)
        commit(item)
    }

    static func splitTitle(_ item: Item) {
        guard item.kind == .note else { return }
        let lines = item.body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = lines.first, lines.count > 1, first.count <= 80 else { return }
        item.title = first.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
        item.body = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Enrichment

    public func enrich(_ item: Item, html: String? = nil) {
        guard item.url != nil, !working.contains(item.id) else { return }
        working.insert(item.id)
        queue.append((item.id, html))
        pump()
    }

    /// Picks up links saved offline or interrupted before finishing.
    public func resumePending(limit: Int = 60) {
        let pending = ItemState.pending.rawValue
        var d = FetchDescriptor<Item>(predicate: #Predicate { $0.stateRaw == pending && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        d.fetchLimit = limit
        for item in (try? context.fetch(d)) ?? [] { enrich(item) }
    }

    /// Posts saved before their network could be read get a second look, once each.
    public func revisitPosts(limit: Int = 40) {
        let store = UserDefaults.standard, key = "revisitedPosts", social = ItemKind.social.rawValue
        var seen = Set(store.stringArray(forKey: key) ?? [])
        let d = FetchDescriptor<Item>(predicate: #Predicate { $0.kindRaw == social && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let due = ((try? context.fetch(d)) ?? []).filter { i in
            i.state != .pending && i.meta.avatarURL == nil && !seen.contains(i.id.uuidString) && i.url.map { SocialNetwork.post(at: $0) != nil || SocialNetwork.isShortLink($0) } == true
        }.prefix(limit)
        guard !due.isEmpty else { return }
        for i in due {
            seen.insert(i.id.uuidString)
            // A post that had its text may have a title written by hand.
            if !i.body.isEmpty { keepsTitle.insert(i.id) }
            enrich(i)
        }
        store.set(Array(seen), forKey: key)
    }

    private func pump() {
        while active < 4, !queue.isEmpty {
            let (id, html) = queue.removeFirst()
            guard let item = item(id), let url = item.url else { working.remove(id); continue }
            let kind = item.kind
            active += 1
            let service = service
            Task { @concurrent [weak self] in
                let known = await CatalogSearch.shared.details(of: url, kind: kind)
                let found = if let known { known } else { await service.keepingFace(service.fetch(url, html: html)) }
                var cover: Data?
                if let c = found.coverURL { cover = await service.image(at: c) }
                if cover == nil, let embed = found.meta.embed, embed.hasPrefix("youtube:") {
                    cover = await service.image(at: YouTube.fallbackThumbnail(String(embed.dropFirst(8))))
                }
                let stored = cover.flatMap { CoverStore.save($0, for: id) }
                if let doc = found.article { ArticleStore.save(doc, for: id) }
                await self?.apply(found, cover: stored, to: id)
            }
        }
    }

    private func apply(_ found: LinkMetadata, cover: StoredCover?, to id: UUID) {
        active -= 1
        working.remove(id)
        defer { pump() }
        guard let item = item(id) else { return }

        let learned = found.title != nil || found.body != nil || found.coverURL != nil
        guard learned else {
            // Keep the link; try again later when there was simply no network.
            item.state = NetworkStatus.shared.isOnline ? .failed : .pending
            item.refreshSearchText()
            commit(item)
            return
        }
        item.urlString = found.url.absoluteString
        item.normalizedURL = URLNormalizer.key(for: found.url)
        item.host = URLNormalizer.displayHost(found.url)
        if !item.kindIsManual, let k = found.kind { item.kind = k }
        if let t = found.title?.nilIfBlank, keepsTitle.remove(id) == nil { item.title = t }
        if let s = found.subtitle?.nilIfBlank { item.subtitle = s }
        if let e = found.excerpt?.nilIfBlank { item.excerpt = e }
        if let b = found.body?.nilIfBlank { item.body = b }
        if let s = found.siteName?.nilIfBlank { item.siteName = s }
        if let i = found.iconURL { item.iconURLString = i.absoluteString }
        var meta = found.meta
        meta.fill(from: item.meta)
        item.meta = meta
        item.add(tags: found.tags)
        if !item.ownsCover {
            if let cover {
                if item.coverAspect > 0 { NotificationCenter.default.post(name: .acervoCoverChanged, object: id) }
                item.coverURLString = found.coverURL?.absoluteString
                item.palette = cover.palette
                item.coverAspect = cover.aspect
            } else if !item.palette.isEmpty, CoverStore.exists(id) {
                item.coverURLString = found.coverURL?.absoluteString
            } else {
                item.coverURLString = nil
                item.coverAspect = 0
                if let theme = meta.themeColor.flatMap({ HexColor($0) }) { item.palette = [theme] }
            }
        }
        item.hasOfflineCopy = found.article != nil
        item.state = .ready
        commit(item)
        onEnriched?(item)
    }

    @discardableResult
    public func store(cover data: Data, on item: Item) -> Bool {
        guard let stored = CoverStore.save(data, for: item.id, maxPixel: 2000) else { return false }
        item.palette = stored.palette
        item.coverAspect = stored.aspect
        return true
    }

    public func replaceCover(_ data: Data, on item: Item) {
        guard store(cover: data, on: item) else { return }
        item.ownsCover = true
        commit(item)
    }

    // MARK: Edits

    public func rename(_ item: Item, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title != item.title else { return }
        item.title = title
        // The page may still be on its way, with a title of its own.
        if working.contains(item.id) { keepsTitle.insert(item.id) }
        commit(item)
    }

    public func commit(_ item: Item) {
        item.touch()
        finish()
    }

    public func commit(_ collection: ItemCollection) {
        collection.touch()
        finish()
    }

    public func update(_ items: [Item], _ change: (Item) -> Void) {
        for i in items { change(i); i.touch() }
        finish()
    }

    private func finish() {
        try? context.save()
        onLocalChange?()
        scheduleSnapshot()
    }

    public func toggleFavorite(_ item: Item) { item.isFavorite.toggle(); commit(item) }
    public func toggleLater(_ item: Item) { item.isLater.toggle(); commit(item) }

    public func setArchived(_ items: [Item], _ value: Bool) {
        update(items) { $0.isArchived = value; if value { $0.isLater = false } }
    }

    public func markOpened(_ item: Item) {
        item.openedAt = .now
        try? context.save()
    }

    public func setProgress(_ value: Double, on item: Item) {
        guard abs(item.progress - value) > 0.02 || value >= 0.98 else { return }
        item.progress = value
        if value >= 0.98, item.isLater { item.isLater = false }
        item.updatedAt = .now
        item.needsUpload = true
        try? context.save()
    }

    // MARK: Trash

    public func moveToTrash(_ items: [Item]) { update(items) { $0.deletedAt = .now } }
    public func restore(_ items: [Item]) { update(items) { $0.deletedAt = nil } }

    public func deleteForever(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let records = items.map { DeletedRecord(name: $0.id.uuidString, type: "Item", zoneKey: $0.zoneKey) }
        for i in items {
            CoverStore.remove(i.id)
            ArticleStore.remove(i.id)
            context.delete(i)
        }
        try? context.save()
        onDelete?(records)
        scheduleSnapshot()
    }

    /// Anything in the trash for more than 30 days leaves for good.
    public func purgeTrash(olderThanDays days: Int = 30) {
        let limit = Date.now.addingTimeInterval(-Double(days) * 86_400)
        let d = FetchDescriptor<Item>(predicate: #Predicate { $0.deletedAt != nil })
        deleteForever(((try? context.fetch(d)) ?? []).filter { ($0.deletedAt ?? .now) < limit })
    }

    // MARK: Collections

    @discardableResult
    public func createCollection(name: String, symbol: String = "square.stack", rule: SmartRule? = nil) -> ItemCollection {
        let c = ItemCollection(name: name, symbol: symbol, sortIndex: (collections().map(\.sortIndex).max() ?? -1) + 1, rule: rule)
        context.insert(c)
        commit(c)
        return c
    }

    /// Items inside a shared collection live in its zone, so everyone sees them.
    public func place(_ item: Item, in shelf: ItemCollection) {
        guard !shelf.isSmart else { return }
        if !item.collectionIDs.contains(shelf.id) { item.collectionIDs += [shelf.id] }
        if shelf.isShared, item.zoneKey != shelf.zoneKey {
            if !item.zoneKey.isEmpty || item.recordSystemFields != nil { onDelete?([DeletedRecord(name: item.id.uuidString, type: "Item", zoneKey: item.zoneKey)]) }
            item.zoneKey = shelf.zoneKey
            item.recordSystemFields = nil
        }
    }

    public func add(_ items: [Item], to shelf: ItemCollection) {
        update(items) { place($0, in: shelf) }
    }

    public func remove(_ items: [Item], from shelf: ItemCollection) {
        update(items) { item in
            item.collectionIDs.removeAll { $0 == shelf.id }
            if shelf.isShared, item.zoneKey == shelf.zoneKey {
                onDelete?([DeletedRecord(name: item.id.uuidString, type: "Item", zoneKey: item.zoneKey)])
                item.zoneKey = ""
                item.recordSystemFields = nil
            }
        }
    }

    public func items(in shelf: ItemCollection) -> [Item] {
        if let rule = shelf.rule { return allItems().filter { rule.matches($0) } }
        let token = JoinedKeys.token(shelf.id.uuidString)
        return (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.collectionKeys.contains(token) && $0.deletedAt == nil }))) ?? []
    }

    /// Removes the shelf. The items stay in the library.
    public func delete(_ shelf: ItemCollection) {
        if !shelf.isSmart { remove(items(in: shelf), from: shelf) }
        let record = DeletedRecord(name: shelf.id.uuidString, type: "Collection", zoneKey: shelf.zoneKey)
        context.delete(shelf)
        try? context.save()
        onDelete?([record])
        finish()
    }

    // MARK: Tags

    public func renameTag(_ old: String, to new: String) {
        let token = JoinedKeys.token(old)
        let hits = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.tagsJoined.contains(token) }))) ?? []
        update(hits) { i in i.tags = i.tags.map { $0 == old ? new.asTag : $0 } }
    }

    public func deleteTag(_ tag: String) {
        let token = JoinedKeys.token(tag)
        let hits = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.tagsJoined.contains(token) }))) ?? []
        update(hits) { i in i.tags.removeAll { $0 == tag } }
    }

    // MARK: Search

    /// Every word must appear somewhere. Titles weigh more than body text.
    public func search(_ text: String, limit: Int = 200) -> [Item] {
        let words = text.folded.split(separator: " ").map(String.init)
        guard let first = words.max(by: { $0.count < $1.count }) else { return [] }
        let d = FetchDescriptor<Item>(predicate: #Predicate { $0.searchText.contains(first) && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let hits = ((try? context.fetch(d)) ?? []).filter { i in words.allSatisfy { i.searchText.contains($0) } }
        return Array(hits.map { i -> (Item, Int) in
            let title = i.title.folded
            let score = words.reduce(0) { $0 + (title.hasPrefix($1) ? 5 : title.contains($1) ? 3 : i.tagsJoined.folded.contains($1) ? 2 : 0) }
            return (i, score)
        }.sorted { $0.1 > $1.1 }.map(\.0).prefix(limit))
    }

    /// Loose match used to gather context for a question: any relevant word counts.
    public func related(to question: String, limit: Int = 8) -> [Item] {
        let stop: Set<String> = ["para", "sobre", "qual", "quais", "que", "com", "uma", "uns", "dos", "das", "meu", "minha", "meus", "salvei", "guardei", "tenho", "algum", "alguma", "coisa", "the", "what", "about", "did", "save", "have", "which", "como", "onde", "quando"]
        let words = question.folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !stop.contains($0) }
        guard !words.isEmpty else { return [] }
        let stems = words.map { $0.count > 5 ? String($0.dropLast()) : $0 }
        return Array(allItems().map { i -> (Item, Int) in
            let title = i.title.folded
            return (i, stems.reduce(0) { $0 + (title.contains($1) ? 4 : i.searchText.contains($1) ? 1 : 0) })
        }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0))
    }

    // MARK: Snapshot

    private func scheduleSnapshot() {
        snapshotTask?.cancel()
        snapshotTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.writeSnapshot()
        }
    }

    @ObservationIgnored public var onSnapshot: (@MainActor () -> Void)?

    public func writeSnapshot() {
        let all = allItems().filter { !$0.isArchived }
        let old = all.filter { $0.createdAt < .now.addingTimeInterval(-14 * 86_400) }
        LibrarySnapshot(
            recent: all.prefix(12).map(LibrarySnapshot.Entry.init),
            later: all.filter(\.isLater).prefix(8).map(LibrarySnapshot.Entry.init),
            rediscover: (old.isEmpty ? all : old).shuffled().prefix(12).map(LibrarySnapshot.Entry.init),
            shelves: collections().filter { !$0.isSmart }.map { .init(id: $0.id, name: $0.name, symbol: $0.symbol, isShared: $0.isShared) },
            topTags: tagCounts().prefix(12).map(\.tag),
            total: all.count
        ).write()
        onSnapshot?()
    }
}
