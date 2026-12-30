import AcervoDesign
import AcervoKit
import CloudKit
import Observation
import OSLog
import SwiftData
import SwiftUI
import WidgetKit

struct Toast: Identifiable, Equatable {
    var id = UUID()
    var text: String
    var itemID: UUID?
    var isArrival = false
    var undo: (@MainActor () -> Void)?
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

@Observable
final class AppModel {
    static let shared = AppModel()

    let library: Library
    let sync: CloudSync
    let router = Router()
    let player = Player()
    let speaker = Speaker()
    let preferences = Preferences()
    let pro = Pro()
    let network = NetworkStatus.shared

    var toast: Toast?
    var isLocked = false
    /// Item wearing a fresh stamp in the grid.
    var freshArrival: UUID?
    var pendingImport: ImportPlan?
    var alert: String?
    /// Goes up when it is a good moment to ask for a review.
    var reviewAsks = 0

    @ObservationIgnored private var learnQueue: [UUID] = []
    @ObservationIgnored private var isLearning = false
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var hasLaunched = false
    @ObservationIgnored let log = Logger(subsystem: "br.dev.fabiosantos.acervo", category: "app")

    private init() {
        let container: ModelContainer
        do { container = try Library.makeContainer() } catch {
            // A store that cannot open is set aside, never deleted, and iCloud refills the new one.
            let old = AppGroup.storeURL
            for suffix in ["", "-wal", "-shm"] {
                let file = URL(filePath: old.path(percentEncoded: false) + suffix)
                try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: "Broken-\(Int(Date.now.timeIntervalSince1970))\(suffix)"))
            }
            CloudSync.startOver()
            container = (try? Library.makeContainer()) ?? (try! Library.makeContainer(inMemory: true))
        }
        library = Library(container: container)
        sync = CloudSync(library: library)
        isLocked = preferences.locks
        library.onEnriched = { [weak self] in self?.queueLearning($0) }
        library.onSnapshot = { WidgetCenter.shared.reloadAllTimelines() }
        network.onReconnect = { [weak self] in
            self?.library.resumePending()
            self?.sync.fetchMissingCovers()
            if self?.sync.mode == .automatic { Task { await self?.sync.syncNow() } }
        }
        player.onProgress = { [weak self] id, value in
            guard let self else { return }
            if let item = library.item(id) { library.setProgress(value, on: item) }
        }
    }

    // MARK: Lifecycle

    func launch() async {
        guard !hasLaunched else { return }
        hasLaunched = true
        pro.start()
        #if DEBUG
        if ProcessInfo.processInfo.environment["ACERVO_DEMO"] != nil { await Demo.fill(self) }
        #if targetEnvironment(simulator)
        Showcase.fill(self)
        #endif
        if let u = ProcessInfo.processInfo.environment["ACERVO_OPEN"].flatMap(URL.init(string:)) { handle(u) }
        #endif
        takeInbox()
        library.purgeTrash()
        library.pruneEntries()
        library.resumePending()
        Task {
            for await _ in Inbox.arrivals { takeInbox() }
        }
        await sync.start()
        sync.fetchMissingCovers()
        if network.isOnline { library.revisitPosts() }
        await refreshFeedsIfStale()
        await Spotlight.indexAll(library)
    }

    func becameActive() {
        guard hasLaunched else { return }
        takeInbox()
        library.resumePending(limit: 20)
        Task {
            if sync.mode == .automatic { await sync.syncNow() }
            await refreshFeedsIfStale()
        }
        inviteToProOnce()
    }

    /// Said a single time, once the library is clearly in use. Every other offer answers something the person tried to do.
    private func inviteToProOnce() {
        guard !pro.isActive, !preferences.sawProInvite, preferences.hasOnboarded, !isLocked, router.sheet == nil, alert == nil,
              preferences.memberSince < .now.addingTimeInterval(-3 * 86_400), library.itemCount >= 20 else { return }
        preferences.sawProInvite = true
        router.sheet = .paywall(.library)
    }

    /// After a few things were saved without trouble. The system decides whether anything shows up.
    private func considerReview() {
        let n = library.itemCount
        guard n >= 12, preferences.reviewAskedAt.map({ $0 < .now.addingTimeInterval(-120 * 86_400) }) ?? true, preferences.memberSince < .now.addingTimeInterval(-86_400) else { return }
        preferences.reviewAskedAt = .now
        reviewAsks += 1
    }

    func takeInbox() {
        let n = library.drainInbox()
        if n > 0 { announceArrival(count: n) }
    }

    func refreshFeedsIfStale() async {
        let stale = library.feeds().filter { ($0.fetchedAt ?? .distantPast) < .now.addingTimeInterval(-1_200) }
        if !stale.isEmpty { await library.refresh(stale) }
    }

    // MARK: Saving

    @discardableResult
    func save(_ capture: Capture, image: Data? = nil) -> Item? {
        guard let item = library.save(capture, image: image) else { return nil }
        announceArrival(count: 1)
        return item
    }

    /// Accepts anything pasted or dropped: links, text or pictures.
    @discardableResult
    func save(text: String) -> Int {
        let urls = URLNormalizer.allURLs(in: text)
        if urls.count > 1, URLNormalizer.isOnlyURL(urls[0].absoluteString), text.split(whereSeparator: \.isWhitespace).allSatisfy({ URLNormalizer.isOnlyURL(String($0)) }) {
            for u in urls { library.save(Capture(url: u)) }
            announceArrival(count: urls.count)
            return urls.count
        }
        return save(Capture.from(text: text)) == nil ? 0 : 1
    }

    private func announceArrival(count: Int) {
        guard let arrival = library.lastArrival else { return }
        withAnimation(Motion.settle) { freshArrival = arrival.id }
        let text = count > 1 ? String(localized: "\(count) itens guardados") : arrival.wasDuplicate ? String(localized: "Você já tinha guardado isto") : String(localized: "Guardado em \(arrival.kind.pluralTitle)")
        show(Toast(text: text, itemID: count == 1 ? arrival.id : nil, isArrival: true))
        if !arrival.wasDuplicate { considerReview() }
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if freshArrival == arrival.id { withAnimation(Motion.quick) { freshArrival = nil } }
        }
    }

    func show(_ t: Toast) {
        withAnimation(Motion.settle) { toast = t }
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(t.undo == nil ? 3.2 : 5))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { toast = nil }
        }
    }

    func dismissToast() { toastTask?.cancel(); withAnimation(Motion.quick) { toast = nil } }

    // MARK: Actions with undo

    func trash(_ items: [Item]) {
        library.moveToTrash(items)
        Haptic.soft.play()
        show(Toast(text: items.count == 1 ? String(localized: "Movido para o Lixo") : String(localized: "\(items.count) itens no Lixo"), undo: { [library] in library.restore(items) }))
    }

    func archive(_ items: [Item]) {
        library.setArchived(items, true)
        Haptic.soft.play()
        show(Toast(text: items.count == 1 ? String(localized: "Arquivado") : String(localized: "\(items.count) itens arquivados"), undo: { [library] in library.setArchived(items, false) }))
    }

    func open(_ item: Item) {
        library.markOpened(item)
        switch item.kind {
        case .music where item.meta.audioURL != nil, .podcast where item.meta.audioURL != nil: player.toggle(item)
        case .podcast where item.podcastFeed != nil: playLatest(item)
        case .article, .video: router.push(.reader(item.id))
        case _ where item.url == nil: router.push(.item(item.id))
        default:
            if item.hasOfflineCopy || item.meta.embed != nil { router.push(.reader(item.id)) } else { openOriginal(item) }
        }
    }

    /// A saved show plays its newest episode, or resumes the one already in the player.
    private func playLatest(_ item: Item) {
        if player.track?.id == item.id { player.toggle(); return }
        guard let feed = item.podcastFeed else { return }
        Task {
            if let e = try? await FeedFinder().read(feed).entries.first(where: { $0.audioURL != nil }) { play(e, of: item) }
            else { show(Toast(text: String(localized: "O episódio não carregou. Confira a conexão."))) }
        }
    }

    func play(_ e: ParsedEntry, of item: Item) {
        guard let audio = e.audioURL else { return }
        if player.track?.entryKey == e.guid { player.toggle(); return }
        var card = CardModel(item)
        card.title = e.title
        card.subtitle = item.displayTitle
        card.meta.durationSeconds = e.durationSeconds > 0 ? e.durationSeconds : nil
        // Same id as the item, so its cassette turns while the episode plays.
        player.play(Player.Track(id: item.id, card: card, url: audio, isPreview: false, entryKey: e.guid))
    }

    func openOriginal(_ item: Item) { if let url = item.url { openLink(url) } }

    func openLink(_ url: URL) {
        #if os(iOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }

    // MARK: Learning

    private func queueLearning(_ item: Item) {
        CardModel.forget(item.id)
        Spotlight.index(item)
        guard preferences.autoSummary || preferences.autoTags else { return }
        learnQueue.append(item.id)
        guard !isLearning else { return }
        isLearning = true
        Task {
            while !learnQueue.isEmpty {
                let id = learnQueue.removeFirst()
                guard let item = library.item(id) else { continue }
                await library.learn(about: item, addsTags: preferences.autoTags, addsSummary: preferences.autoSummary)
            }
            isLearning = false
        }
    }

    // MARK: URLs

    func handle(_ url: URL) {
        if url.isFileURL { readImport(url); return }
        guard url.scheme == "acervo" else { return }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host() {
        case "item": if let id = UUID(uuidString: url.lastPathComponent) { router.reveal(id) }
        case "add": router.sheet = .add(text: q.first { $0.name == "url" }?.value)
        case "catalog": router.openCatalog(q.first { $0.name == "in" }?.value.flatMap(Catalog.init(rawValue:)), text: q.first { $0.name == "q" }?.value ?? "")
        case "paste": pasteIntoLibrary()
        case "rediscover": router.sheet = .rediscover
        case "search": router.searchText = q.first { $0.name == "q" }?.value ?? ""; if router.isCompact { router.tab = .search } else { router.place = .search }
        case "open": if let i = UUID(uuidString: url.lastPathComponent).flatMap(library.item) { router.reveal(i.id); open(i) }
        case "feeds": router.popToRoot(); if router.isCompact { router.tab = .feeds } else { router.place = .feeds }
        case "collections": router.popToRoot(); if router.isCompact { router.tab = .collections } else { router.place = .collections }
        case "card": router.sheet = .libraryCard
        case "pro": router.sheet = .paywall(q.first { $0.name == "for" }?.value.flatMap(ProFeature.init) ?? .library)
        #if DEBUG && os(macOS)
        case "shot": Demo.snapshot(url)
        case "film": Demo.film(url)
        #endif
        case "later": router.tab = .library; router.popToRoot(); router.show(.later)
        default: break
        }
    }

    func pasteIntoLibrary() {
        #if os(iOS)
        let p = UIPasteboard.general
        if let u = p.url { save(Capture(url: u)) } else if let s = p.string { save(text: s) } else if let i = p.image?.jpegData(compressionQuality: 0.92) { save(Capture(), image: i) } else { show(Toast(text: String(localized: "Não há nada copiado"))) }
        #else
        let p = NSPasteboard.general
        if let s = p.string(forType: .URL) ?? p.string(forType: .string) { save(text: s) }
        else if let i = p.data(forType: .png) ?? p.data(forType: .tiff) { save(Capture(), image: i) } else { show(Toast(text: String(localized: "Não há nada copiado"))) }
        #endif
    }

    func readImport(_ file: URL) {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        do {
            pendingImport = try Importer.read(try Data(contentsOf: file), fileName: file.lastPathComponent)
            router.sheet = .importer
        } catch { alert = error.localizedDescription }
    }
}

extension AppModel {
    /// Someone sent an iCloud link to a collection and the person opened it.
    func join(_ metadata: CKShare.Metadata) {
        Task {
            do {
                try await sync.accept(metadata)
                Haptic.success.play()
                show(Toast(text: String(localized: "Vocês agora dividem esta coleção")))
                if router.isCompact { router.tab = .collections } else { router.place = .collections }
            } catch { alert = error.localizedDescription }
        }
    }
}

extension Item {
    /// Feed of a saved show. An episode already carries its own audio.
    var podcastFeed: URL? { kind == .podcast && meta.audioURL == nil ? meta.feedURLs?.first.flatMap(URL.init(string:)) : nil }
}
