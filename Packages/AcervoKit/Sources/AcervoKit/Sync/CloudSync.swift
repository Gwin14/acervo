import CloudKit
import Foundation
import Observation
import OSLog
import SwiftData
#if os(macOS)
import Security
#endif

public enum SyncMode: String, CaseIterable, Sendable, Identifiable {
    case automatic, onDemand, off
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: String(localized: "Automática")
        case .onDemand: String(localized: "Só quando eu pedir")
        case .off: String(localized: "Desligada")
        }
    }

    public var detail: String {
        switch self {
        case .automatic: String(localized: "Mudanças aparecem em todos os aparelhos em segundos.")
        case .onDemand: String(localized: "Tudo fica neste aparelho até você tocar em Sincronizar.")
        case .off: String(localized: "O Acervo funciona só neste aparelho.")
        }
    }
}

/// Keeps the library in step with iCloud through two `CKSyncEngine`s: one for
/// the personal database, one for collections other people shared.
@MainActor
@Observable
public final class CloudSync {
    public enum Status: Equatable, Sendable {
        case off
        case unavailable(String)
        case idle
        case syncing
        case failed(String)
    }

    public private(set) var status: Status = .off
    public private(set) var lastSync: Date?
    public private(set) var pendingCount = 0
    public var mode: SyncMode {
        didSet {
            guard oldValue != mode else { return }
            AppGroup.defaults.set(mode.rawValue, forKey: "syncMode")
            Task { await restart() }
        }
    }

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var privateEngine: CKSyncEngine?
    @ObservationIgnored private var sharedEngine: CKSyncEngine?
    @ObservationIgnored private var restarting: Task<Void, Never>?
    @ObservationIgnored private var enqueueTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "br.dev.fabiosantos.acervo", category: "sync")
    @ObservationIgnored private var journal: SyncJournal
    @ObservationIgnored private var coverQueue: [(id: UUID, addresses: [URL])] = []
    @ObservationIgnored private var coversUnderway: Set<UUID> = []
    @ObservationIgnored private var coversActive = 0

    /// Creating a container without the entitlement crashes, so ask first.
    public static let isEntitled: Bool = {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String] else { return false }
        return value.contains(AppGroup.cloudContainer)
        #else
        return ProcessInfo.processInfo.environment["ACERVO_HOME"] == nil
        #endif
    }()

    @ObservationIgnored public private(set) lazy var container = CKContainer(identifier: AppGroup.cloudContainer)

    public init(library: Library) {
        self.library = library
        self.mode = AppGroup.defaults.string(forKey: "syncMode").flatMap(SyncMode.init) ?? .automatic
        self.lastSync = AppGroup.defaults.object(forKey: "lastSync") as? Date
        self.journal = SyncJournal.load()
        library.onLocalChange = { [weak self] in self?.scheduleEnqueue() }
        library.onDelete = { [weak self] in self?.recordDeletions($0) }
    }

    // MARK: Lifecycle

    public func start() async { await restart() }

    /// One at a time: two restarts together would leave two engines on the same data.
    private func restart() async {
        let previous = restarting
        let next = Task { await previous?.value; await connect() }
        restarting = next
        await next.value
    }

    private func connect() async {
        privateEngine = nil
        sharedEngine = nil
        refreshPending()
        guard mode != .off else { status = .off; return }
        guard Self.isEntitled else {
            status = .unavailable(String(localized: "Esta versão do app foi compilada sem acesso ao iCloud."))
            return
        }
        do {
            switch try await container.accountStatus() {
            case .available: break
            case .noAccount:
                status = .unavailable(String(localized: "Entre no iCloud nos Ajustes do aparelho para sincronizar."))
                return
            case .restricted:
                status = .unavailable(String(localized: "O iCloud está restrito neste aparelho."))
                return
            default:
                status = .unavailable(String(localized: "O iCloud não está respondendo agora."))
                return
            }
        } catch {
            status = .unavailable(error.localizedDescription)
            return
        }
        privateEngine = makeEngine(database: container.privateCloudDatabase, name: "private")
        sharedEngine = makeEngine(database: container.sharedCloudDatabase, name: "shared")
        status = .idle
        enqueueDirty()
        if mode == .automatic { await syncNow() }
    }

    private func makeEngine(database: CKDatabase, name: String) -> CKSyncEngine {
        let state = (try? Data(contentsOf: Self.stateURL(name))).flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var config = CKSyncEngine.Configuration(database: database, stateSerialization: state, delegate: self)
        config.automaticallySync = mode == .automatic
        let engine = CKSyncEngine(config)
        if state == nil, name == "private" {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: ZoneAddress(key: "").zoneID))])
            markEverythingDirty()
        }
        return engine
    }

    private static func stateURL(_ name: String) -> URL { AppGroup.sync.appending(path: "\(name).state") }

    /// Fetches then sends. The only way data moves in on-demand mode.
    public func syncNow() async {
        if privateEngine == nil, mode != .off { await restart() }
        guard let privateEngine, let sharedEngine else { return }
        status = .syncing
        enqueueDirty()
        do {
            try await privateEngine.fetchChanges()
            try await sharedEngine.fetchChanges()
            try await privateEngine.sendChanges()
            try await sharedEngine.sendChanges()
            lastSync = .now
            AppGroup.defaults.set(lastSync, forKey: "lastSync")
            status = .idle
        } catch {
            log.error("sync failed: \(error)")
            status = .failed(Self.explain(error))
        }
        refreshPending()
        fetchMissingCovers()
    }

    public enum Homecoming: Equatable, Sendable {
        case found(items: Int, collections: Int)
        case nothing
        case unavailable(String)
        case failed(String)
    }

    /// For someone who already uses Acervo elsewhere: brings the whole library from iCloud and says what came.
    public func bringEverything() async -> Homecoming {
        if mode == .off { mode = .automatic }
        // The sync that starts with the app may be halfway through.
        await restarting?.value
        if library.isBare {
            // With nothing here, ask for everything again instead of only for what changed since the last time.
            forgetState()
            await restart()
            if mode == .onDemand { await syncNow() }
        } else {
            await syncNow()
        }
        switch status {
        case .unavailable(let why): return .unavailable(why)
        case .failed(let why): return .failed(why)
        default: break
        }
        return library.isBare ? .nothing : .found(items: library.itemCount, collections: library.collections().count)
    }

    static func explain(_ error: any Error) -> String {
        guard let e = error as? CKError else { return error.localizedDescription }
        return switch e.code {
        case .networkUnavailable, .networkFailure: String(localized: "Sem conexão. Suas mudanças estão guardadas e vão subir depois.")
        case .quotaExceeded: String(localized: "Seu iCloud está cheio.")
        case .notAuthenticated: String(localized: "Entre no iCloud para sincronizar.")
        case .requestRateLimited, .serviceUnavailable, .zoneBusy: String(localized: "O iCloud pediu para tentar daqui a pouco.")
        default: e.localizedDescription
        }
    }

    // MARK: Outgoing changes

    private func scheduleEnqueue() {
        enqueueTask?.cancel()
        enqueueTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.enqueueDirty()
        }
    }

    private func engine(forZone key: String) -> CKSyncEngine? { ZoneAddress(key: key).isInSharedDatabase ? sharedEngine : privateEngine }

    private func enqueueDirty() {
        defer { refreshPending() }
        guard privateEngine != nil else { return }
        let context = library.context
        for i in (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.needsUpload }))) ?? [] { enqueueSave(i.id, zoneKey: i.zoneKey) }
        for c in (try? context.fetch(FetchDescriptor<ItemCollection>(predicate: #Predicate { $0.needsUpload }))) ?? [] { enqueueSave(c.id, zoneKey: c.zoneKey) }
        for f in (try? context.fetch(FetchDescriptor<Feed>(predicate: #Predicate { $0.needsUpload }))) ?? [] { enqueueSave(f.id, zoneKey: "") }
        for d in journal.deletions {
            let id = CKRecord.ID(recordName: d.name, zoneID: ZoneAddress(key: d.zoneKey).zoneID)
            engine(forZone: d.zoneKey)?.state.add(pendingRecordZoneChanges: [.deleteRecord(id)])
        }
        journal.deletions = []
        journal.save()
    }

    private func enqueueSave(_ id: UUID, zoneKey: String) {
        let recordID = CKRecord.ID(recordName: id.uuidString, zoneID: ZoneAddress(key: zoneKey).zoneID)
        engine(forZone: zoneKey)?.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
    }

    private func recordDeletions(_ records: [Library.DeletedRecord]) {
        journal.deletions.append(contentsOf: records)
        journal.save()
        scheduleEnqueue()
    }

    private func refreshPending() {
        let n = (try? library.context.fetchCount(FetchDescriptor<Item>(predicate: #Predicate { $0.needsUpload }))) ?? 0
        pendingCount = n + journal.deletions.count
    }

    private func markEverythingDirty() {
        let context = library.context
        for i in (try? context.fetch(FetchDescriptor<Item>())) ?? [] where i.zoneKey.isEmpty { i.needsUpload = true; i.recordSystemFields = nil }
        for c in (try? context.fetch(FetchDescriptor<ItemCollection>())) ?? [] where c.zoneKey.isEmpty { c.needsUpload = true; c.recordSystemFields = nil }
        for f in (try? context.fetch(FetchDescriptor<Feed>())) ?? [] { f.needsUpload = true; f.recordSystemFields = nil }
        try? context.save()
    }

    fileprivate func buildRecord(_ id: CKRecord.ID, isShared: Bool) -> CKRecord? {
        guard let uuid = UUID(uuidString: id.recordName) else { return nil }
        let key = ZoneAddress(zoneID: id.zoneID, isSharedDatabase: isShared).key
        if let item = library.item(uuid), item.zoneKey == key { return RecordMapper.record(for: item) }
        if let c = library.collection(uuid), c.zoneKey == key { return RecordMapper.record(for: c) }
        if key.isEmpty, let f = feed(uuid) { return RecordMapper.record(for: f) }
        return nil
    }

    private func feed(_ id: UUID) -> Feed? {
        var d = FetchDescriptor<Feed>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? library.context.fetch(d).first
    }

    // MARK: Incoming changes

    private func receive(_ record: CKRecord, isShared: Bool) {
        guard let id = UUID(uuidString: record.recordID.recordName) else { return }
        let key = ZoneAddress(zoneID: record.recordID.zoneID, isSharedDatabase: isShared).key
        let context = library.context
        switch record.recordType {
        case "Item":
            let item: Item
            if let local = library.item(id) {
                if RecordMapper.keepsLocal(needsUpload: local.needsUpload, localDate: local.updatedAt, record: record) {
                    if local.zoneKey == key { local.recordSystemFields = RecordMapper.systemFields(of: record) }
                    return
                }
                item = local
            } else {
                item = Item(id: id)
                context.insert(item)
            }
            if RecordMapper.apply(record, to: item, zoneKey: key) { wantCover(for: item) }
            // The picture may have come with the record.
            else if record["cover"] is CKAsset { NotificationCenter.default.post(name: .acervoCoverChanged, object: id) }
        case "Collection":
            let c: ItemCollection
            if let local = library.collection(id) {
                if RecordMapper.keepsLocal(needsUpload: local.needsUpload, localDate: local.updatedAt, record: record) {
                    if local.zoneKey == key { local.recordSystemFields = RecordMapper.systemFields(of: record) }
                    return
                }
                c = local
            } else {
                c = ItemCollection(id: id, name: "")
                context.insert(c)
            }
            RecordMapper.apply(record, to: c, zoneKey: key)
        case "Feed":
            let url: String = record.encryptedValues["url"] ?? ""
            guard !url.isEmpty else { return }
            // Two devices may follow the same feed before their first sync.
            let twin = try? context.fetch(FetchDescriptor<Feed>(predicate: #Predicate { $0.urlString == url && $0.id != id })).first
            if let twin { context.delete(twin); recordDeletions([.init(name: twin.id.uuidString, type: "Feed", zoneKey: "")]) }
            let f = feed(id) ?? { let f = Feed(id: id, url: URL(string: url) ?? URL(string: "https://invalid.local")!, title: ""); context.insert(f); return f }()
            RecordMapper.apply(record, to: f)
        case CKRecord.SystemType.share:
            guard let share = record as? CKShare, let url = share.url else { return }
            for c in library.collections() where c.zoneKey == key { c.shareURLString = url.absoluteString }
        default: break
        }
    }

    private func remove(recordID: CKRecord.ID, type: String, isShared: Bool) {
        guard let id = UUID(uuidString: recordID.recordName) else { return }
        let key = ZoneAddress(zoneID: recordID.zoneID, isSharedDatabase: isShared).key
        let context = library.context
        // A record that merely moved zones is still alive under its new address.
        if type == "Item", let i = library.item(id), i.zoneKey == key { CoverStore.remove(id); ArticleStore.remove(id); context.delete(i) }
        if type == "Collection", let c = library.collection(id), c.zoneKey == key { context.delete(c) }
        if type == "Feed", let f = feed(id) { context.delete(f) }
    }

    private func dropZone(_ key: String) {
        guard !key.isEmpty else { return }
        let context = library.context
        for c in library.collections() where c.zoneKey == key { context.delete(c) }
        for i in (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.zoneKey == key }))) ?? [] { context.delete(i) }
        try? context.save()
    }

    /// Only the address of a cover travels through iCloud, so each device downloads the picture itself.
    /// A first sync brings hundreds of them: a few at a time, or most would time out.
    private func wantCover(for item: Item) {
        let addresses = Self.coverAddresses(item)
        guard !addresses.isEmpty, coversUnderway.insert(item.id).inserted else { return }
        coverQueue.append((item.id, addresses))
        pumpCovers()
    }

    private static func coverAddresses(_ item: Item) -> [URL] {
        var all = [item.coverURL].compactMap(\.self)
        if let e = item.meta.embed, e.hasPrefix("youtube:") { all.append(YouTube.fallbackThumbnail(String(e.dropFirst(8)))) }
        return all
    }

    /// Covers that did not make it last time get another chance.
    public func fetchMissingCovers() {
        let all = (try? library.context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.deletedAt == nil && $0.coverAspect > 0 }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        for i in all where !i.ownsCover && !CoverStore.exists(i.id) { wantCover(for: i) }
    }

    private func pumpCovers() {
        while coversActive < 6, !coverQueue.isEmpty {
            let (id, addresses) = coverQueue.removeFirst()
            coversActive += 1
            Task { @concurrent [weak self] in
                var isSaved = false
                for url in addresses where !isSaved {
                    if let data = await MetadataService.shared.image(at: url) { isSaved = CoverStore.save(data, for: id) != nil }
                }
                await self?.coverArrived(id, isSaved: isSaved)
            }
        }
    }

    private func coverArrived(_ id: UUID, isSaved: Bool) {
        coversActive -= 1
        coversUnderway.remove(id)
        if isSaved { NotificationCenter.default.post(name: .acervoCoverChanged, object: id) }
        pumpCovers()
    }

    // MARK: Sharing

    public enum ShareAccess: String, CaseIterable, Sendable, Identifiable {
        case anyone, invited
        public var id: String { rawValue }
    }

    public struct Person: Identifiable, Sendable, Hashable {
        public var id: String
        public var name: String
        public var isOwner: Bool
        public var hasAccepted: Bool
        public var isMe: Bool
    }

    /// Moves the collection to its own zone and returns a link for other people.
    public func share(_ shelf: ItemCollection, access: ShareAccess) async throws -> CKShare {
        guard let privateEngine else { throw ShareError.syncIsOff }
        if shelf.isShared, let existing = try? await loadShare(for: shelf) {
            existing.publicPermission = access == .anyone ? .readWrite : .none
            return try await saveShare(existing, for: shelf)
        }
        let address = ZoneAddress.owned(collection: shelf.id)
        let zone = CKRecordZone(zoneID: address.zoneID)
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [zone], deleting: [])

        let items = library.items(in: shelf)
        library.onDelete?(items.map { .init(name: $0.id.uuidString, type: "Item", zoneKey: $0.zoneKey) } + [.init(name: shelf.id.uuidString, type: "Collection", zoneKey: shelf.zoneKey)])
        shelf.zoneKey = address.key
        shelf.recordSystemFields = nil
        shelf.touch()
        library.update(items) { $0.zoneKey = address.key; $0.recordSystemFields = nil }

        let share = CKShare(recordZoneID: zone.zoneID)
        share[CKShare.SystemFieldKey.title] = shelf.name
        share[CKShare.SystemFieldKey.shareType] = "br.dev.fabiosantos.acervo.collection"
        share.publicPermission = access == .anyone ? .readWrite : .none
        let saved = try await saveShare(share, for: shelf)
        enqueueDirty()
        try await privateEngine.sendChanges()
        return saved
    }

    private func saveShare(_ share: CKShare, for shelf: ItemCollection) async throws -> CKShare {
        let result = try await container.privateCloudDatabase.modifyRecords(saving: [share], deleting: [])
        guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else { throw ShareError.failed }
        shelf.shareURLString = saved.url?.absoluteString
        try? library.context.save()
        return saved
    }

    public func loadShare(for shelf: ItemCollection) async throws -> CKShare {
        let zone = ZoneAddress(key: shelf.zoneKey)
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.zoneID)
        let database = zone.isInSharedDatabase ? container.sharedCloudDatabase : container.privateCloudDatabase
        guard let share = try await database.record(for: id) as? CKShare else { throw ShareError.failed }
        return share
    }

    public func people(in shelf: ItemCollection) async -> [Person] {
        guard shelf.isShared, let share = try? await loadShare(for: shelf) else { return [] }
        return share.participants.map { p in
            let name = p.userIdentity.nameComponents.map { $0.formatted(.name(style: .medium)) }?.nilIfBlank
                ?? p.userIdentity.lookupInfo?.emailAddress ?? String(localized: "Convidado")
            return Person(id: p.participantID, name: name, isOwner: p.role == .owner, hasAccepted: p.acceptanceStatus == .accepted, isMe: p == share.currentUserParticipant)
        }
    }

    /// Owner: stops sharing and brings everything back home. Guest: leaves.
    public func stopSharing(_ shelf: ItemCollection) async throws {
        let address = ZoneAddress(key: shelf.zoneKey)
        if address.isInSharedDatabase {
            _ = try await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [address.zoneID])
            dropZone(shelf.zoneKey)
        } else {
            let items = library.items(in: shelf)
            shelf.zoneKey = ""
            shelf.shareURLString = nil
            shelf.recordSystemFields = nil
            shelf.touch()
            library.update(items) { $0.zoneKey = ""; $0.recordSystemFields = nil }
            _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [address.zoneID])
        }
    }

    public func accept(_ metadata: CKShare.Metadata) async throws {
        if mode == .off { mode = .automatic }
        _ = try await container.accept(metadata)
        if sharedEngine == nil { await restart() }
        try await sharedEngine?.fetchChanges()
        try? library.context.save()
    }

    public enum ShareError: LocalizedError, Sendable {
        case syncIsOff, failed
        public var errorDescription: String? {
            switch self {
            case .syncIsOff: String(localized: "Ligue a sincronização com o iCloud para compartilhar.")
            case .failed: String(localized: "O iCloud não conseguiu criar o link agora. Tente de novo em instantes.")
            }
        }
    }
}

// MARK: - Engine events

extension CloudSync: CKSyncEngineDelegate {
    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        let isShared = syncEngine === sharedEngine
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) { try? data.write(to: Self.stateURL(isShared ? "shared" : "private"), options: .atomic) }

        case .accountChange(let change):
            switch change.changeType {
            case .signIn: if !isShared { markEverythingDirty(); enqueueDirty() }
            case .signOut: forgetState(); status = .unavailable(String(localized: "Entre no iCloud nos Ajustes do aparelho para sincronizar."))
            case .switchAccounts:
                // Never pour one person's library into another account silently.
                forgetState()
                mode = .off
                status = .unavailable(String(localized: "A conta do iCloud mudou. Ligue a sincronização para usar esta conta."))
            @unknown default: break
            }

        case .fetchedDatabaseChanges(let changes):
            for d in changes.deletions { dropZone(ZoneAddress(zoneID: d.zoneID, isSharedDatabase: isShared).key) }

        case .fetchedRecordZoneChanges(let changes):
            // Collections first, so items never point to an unknown shelf.
            for m in changes.modifications.sorted(by: { $0.record.recordType < $1.record.recordType }) { receive(m.record, isShared: isShared) }
            for d in changes.deletions { remove(recordID: d.recordID, type: d.recordType, isShared: isShared) }
            try? library.context.save()
            library.writeSnapshot()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords { confirm(record, isShared: isShared) }
            for failure in sent.failedRecordSaves { recover(failure, isShared: isShared, engine: syncEngine) }
            try? library.context.save()
            refreshPending()

        case .willFetchChanges, .willSendChanges:
            status = .syncing
        case .didFetchChanges, .didSendChanges:
            if status == .syncing { status = .idle }
            lastSync = .now
            AppGroup.defaults.set(lastSync, forKey: "lastSync")
        case .sentDatabaseChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break
        @unknown default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let isShared = syncEngine === sharedEngine
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] id in
            guard let record = await self?.buildRecord(id, isShared: isShared) else {
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
                return nil
            }
            return record
        }
    }

    private func confirm(_ record: CKRecord, isShared: Bool) {
        guard let id = UUID(uuidString: record.recordID.recordName) else { return }
        let fields = RecordMapper.systemFields(of: record)
        let sentDate = record["updatedAt"] as? Date ?? .distantPast
        // Edits made while the upload was in flight stay dirty.
        if let i = library.item(id) { i.recordSystemFields = fields; if i.updatedAt <= sentDate.addingTimeInterval(0.01) { i.needsUpload = false } }
        else if let c = library.collection(id) { c.recordSystemFields = fields; if c.updatedAt <= sentDate.addingTimeInterval(0.01) { c.needsUpload = false } }
        else if let f = feed(id) { f.recordSystemFields = fields; f.needsUpload = false }
    }

    private func recover(_ failure: CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave, isShared: Bool, engine: CKSyncEngine) {
        let id = failure.record.recordID
        switch failure.error.code {
        case .serverRecordChanged:
            guard let server = failure.error.serverRecord else { return }
            receive(server, isShared: isShared)
            if let uuid = UUID(uuidString: id.recordName), let item = library.item(uuid), item.needsUpload { engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)]) }
        case .zoneNotFound:
            guard !isShared else { return }
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
            clearSystemFields(id)
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        case .unknownItem:
            clearSystemFields(id)
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        default:
            // Network, rate limit and similar errors are retried by the engine.
            log.debug("record \(id.recordName) will retry: \(failure.error.localizedDescription)")
        }
    }

    private func clearSystemFields(_ id: CKRecord.ID) {
        guard let uuid = UUID(uuidString: id.recordName) else { return }
        library.item(uuid)?.recordSystemFields = nil
        library.collection(uuid)?.recordSystemFields = nil
        feed(uuid)?.recordSystemFields = nil
    }

    /// Forgets how far the last sync went, so the next one fetches everything.
    public static func startOver() {
        for n in ["private", "shared"] { try? FileManager.default.removeItem(at: stateURL(n)) }
    }

    private func forgetState() {
        Self.startOver()
        privateEngine = nil
        sharedEngine = nil
    }
}

extension Notification.Name {
    /// Object is the item `UUID` whose cover file was replaced.
    public static let acervoCoverChanged = Notification.Name("acervoCoverChanged")
}

/// Deletions made while sync is off or before the engine exists.
struct SyncJournal: Codable {
    var deletions: [Library.DeletedRecord] = []

    static var url: URL { AppGroup.sync.appending(path: "journal.json") }
    static func load() -> SyncJournal { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SyncJournal.self, from: $0) } ?? SyncJournal() }
    func save() { try? JSONEncoder().encode(self).write(to: Self.url, options: .atomic) }
}
