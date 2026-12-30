import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

struct Sidebar: View {
    @Environment(AppModel.self) private var app
    @Query(sort: [SortDescriptor(\ItemCollection.sortIndex), SortDescriptor(\ItemCollection.createdAt)]) private var collections: [ItemCollection]
    @Query(sort: \Feed.title) private var feeds: [Feed]
    @Query(filter: #Predicate<Item> { $0.deletedAt == nil && !$0.isArchived }) private var items: [Item]
    @Query(filter: #Predicate<FeedEntry> { !$0.isRead }) private var unread: [FeedEntry]
    @AppStorage("sidebar.kinds") private var showsKinds = true
    @AppStorage("sidebar.collections") private var showsCollections = true
    @AppStorage("sidebar.feeds") private var showsFeeds = true
    @AppStorage("sidebar.tags") private var showsTags = false

    var body: some View {
        @Bindable var router = app.router
        let kindCounts = Dictionary(grouping: items, by: \.kindRaw).mapValues(\.count)
        let unreadByFeed = Dictionary(grouping: unread, by: \.feedID).mapValues(\.count)
        List(selection: $router.place) {
            Section {
                row("Biblioteca", "books.vertical", .scope(.all), items.count)
                row("Favoritos", "heart", .scope(.favorites), items.count { $0.isFavorite })
                row("Para depois", "clock", .scope(.later), items.count { $0.isLater })
                row("Buscar", "magnifyingglass", .search, 0)
                row("Catálogos", "rectangle.stack.badge.plus", .catalogs, 0)
            }
            Section("Tipos", isExpanded: $showsKinds) {
                ForEach(ItemKind.allCases.filter { kindCounts[$0.rawValue] != nil }) { k in row("\(k.pluralTitle)", k.symbol, .scope(.kind(k)), kindCounts[k.rawValue] ?? 0) }
            }
            Section("Coleções", isExpanded: $showsCollections) {
                ForEach(collections) { c in
                    HStack {
                        Label(c.name, systemImage: c.symbol)
                        if c.isShared { Spacer(); Image(systemName: "person.2.fill").imageScale(.small).foregroundStyle(.secondary).accessibilityLabel(Text("Compartilhada")) }
                    }
                    .tag(Place.scope(.collection(c.id)))
                    .contextMenu { CollectionMenu(collection: c) }
                    .dropDestination(for: ItemDrag.self) { drags, _ in receive(drags, c) }
                }
                .onMove { from, to in
                    var all = collections
                    all.move(fromOffsets: from, toOffset: to)
                    for (i, c) in all.enumerated() where c.sortIndex != i { c.sortIndex = i; app.library.commit(c) }
                }
                Button("Nova coleção", systemImage: "plus") { router.sheet = .editCollection(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section("Feeds", isExpanded: $showsFeeds) {
                row("Tudo", "tray", .feeds, unread.count)
                ForEach(feeds) { f in
                    Label { Text(f.title).lineLimit(1) } icon: { SiteIcon(url: f.iconURL, name: f.title, size: 18) }
                        .badge(unreadByFeed[f.id] ?? 0)
                        .tag(Place.feed(f.id))
                        .contextMenu { FeedMenu(feed: f) }
                }
                Button("Seguir um feed", systemImage: "plus") { router.sheet = .addFeed }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section("Tags", isExpanded: $showsTags) {
                ForEach(tags, id: \.0) { t in
                    Label(t.0, systemImage: "number").badge(t.1).tag(Place.scope(.tag(t.0))).contextMenu { TagMenu(tag: t.0) }
                }
            }
            Section {
                row("Arquivo", "archivebox", .scope(.archive), 0)
                row("Lixo", "trash", .scope(.trash), 0)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Acervo")
        .modifier(SyncFooter())
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Ajustes", systemImage: "gearshape") { router.sheet = .settings }
            }
        }
        #endif
    }

    private var tags: [(String, Int)] {
        var counts: [String: Int] = [:]
        for i in items { for t in i.tags { counts[t, default: 0] += 1 } }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(40).map { ($0.key, $0.value) }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, _ place: Place, _ count: Int) -> some View {
        Label(title, systemImage: symbol).badge(count).tag(place)
    }

    private func receive(_ drags: [ItemDrag], _ c: ItemCollection) {
        guard !c.isSmart else { return }
        let items = drags.compactMap { app.library.item($0.id) }
        app.library.add(items, to: c)
        Haptic.success.play()
        app.show(Toast(text: String(localized: "Adicionado a \(c.name)")))
    }
}

/// On the Mac the list stops above the line: the system only blurs what passes under it when the window opens with the list.
private struct SyncFooter: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        VStack(spacing: 0) { content; Divider(); SyncStrip() }
        #else
        content.safeAreaBar(edge: .bottom, spacing: 0) { SyncStrip() }
        #endif
    }
}

/// Quiet line that says whether everything is safe in iCloud.
struct SyncStrip: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button {
            Task { await app.sync.syncNow() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).symbolEffect(.pulse, isActive: app.sync.status == .syncing)
                Text(text).lineLimit(2)
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(app.sync.mode == .off)
        .help(Text("Sincronizar agora"))
    }

    private var symbol: String {
        switch app.sync.status {
        case .off: "icloud.slash"
        case .unavailable, .failed: "exclamationmark.icloud"
        case .syncing: "arrow.trianglehead.2.clockwise.rotate.90.icloud"
        case .idle: app.sync.pendingCount > 0 ? "icloud.and.arrow.up" : "checkmark.icloud"
        }
    }

    private var text: String {
        switch app.sync.status {
        case .off: return String(localized: "Só neste aparelho")
        case .unavailable: return String(localized: "iCloud indisponível")
        case .failed(let why): return why
        case .syncing: return String(localized: "Sincronizando")
        case .idle:
            if app.sync.pendingCount > 0 { return String(localized: "\(app.sync.pendingCount) mudanças para enviar") }
            guard let d = app.sync.lastSync else { return String(localized: "Tudo em dia") }
            return String(localized: "Em dia, \(d.formatted(.relative(presentation: .named)))")
        }
    }
}

struct TagMenu: View {
    let tag: String
    @Environment(AppModel.self) private var app
    var body: some View {
        Button("Apagar tag", systemImage: "trash", role: .destructive) { app.library.deleteTag(tag) }
    }
}

struct CollectionMenu: View {
    let collection: ItemCollection
    @Environment(AppModel.self) private var app
    var body: some View {
        Button("Editar", systemImage: "pencil") { app.router.sheet = collection.isSmart ? .editSmart(collection.id) : .editCollection(collection.id) }
        if !collection.isSmart { Button(collection.isShared ? "Gerenciar compartilhamento" : "Compartilhar", systemImage: "person.badge.plus") { app.router.sheet = .shareCollection(collection.id) } }
        Divider()
        Button("Apagar coleção", systemImage: "trash", role: .destructive) {
            if app.router.place == .scope(.collection(collection.id)) { app.router.place = .scope(.all) }
            app.library.delete(collection)
        }
    }
}
