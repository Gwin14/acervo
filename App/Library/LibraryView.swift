import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

struct LibraryView: View {
    let scope: LibraryScope
    @Environment(AppModel.self) private var app
    @State private var kind: ItemKind?
    @State private var confirmsEmptying = false
    @Environment(\.isCovered) private var isCovered

    var body: some View {
        ItemsQuery(scope, sort: app.preferences.sort) { items in
            LibraryContent(scope: scope, items: kind.map { k in items.filter { $0.kind == k } } ?? items, all: items, kind: $kind)
                .toolbar { if !isCovered { toolbar(items) } }
        }
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle(title)
        .largeTitle()
        // The actions for the selection take the place of the tabs. With both, they end up behind them.
        .hidesTabBar(app.router.isCompact && app.router.isSelecting)
        .modifier(AcceptsDrops())
        .confirmationDialog("Apagar tudo do Lixo?", isPresented: $confirmsEmptying, titleVisibility: .visible) {
            Button("Apagar para sempre", role: .destructive) { app.library.deleteForever(app.library.allItems(includingTrash: true).filter(\.isInTrash)); Haptic.warning.play() }
        } message: { Text("Não dá para desfazer.") }
        .onDisappear { if app.router.isSelecting { app.router.endSelecting() } }
        .onChange(of: isCovered) { _, covered in if covered, app.router.isSelecting { app.router.endSelecting() } }
    }

    private var title: String {
        if app.router.isSelecting { return app.router.selection.isEmpty ? String(localized: "Selecionar") : String(localized: "\(app.router.selection.count) selecionados") }
        switch scope {
        case .all: return String(localized: "Biblioteca")
        case .favorites: return String(localized: "Favoritos")
        case .later: return String(localized: "Para depois")
        case .archive: return String(localized: "Arquivo")
        case .trash: return String(localized: "Lixo")
        case .kind(let k): return k.pluralTitle
        case .tag(let t): return "#" + t
        case .collection(let id): return app.library.collection(id)?.name ?? String(localized: "Coleção")
        }
    }

    @ToolbarContentBuilder private func toolbar(_ items: [Item]) -> some ToolbarContent {
        let router = app.router
        if router.isSelecting {
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) { Button(router.selection.count == items.count ? "Nenhum" : "Todos") { router.selection = router.selection.count == items.count ? [] : Set(items.map(\.id)) } }
            ToolbarItem(placement: .topBarTrailing) { Button("Concluir", systemImage: "checkmark") { withAnimation(Motion.quick) { router.endSelecting() } }.tint(Ink.accentFill).buttonStyle(.glassProminent) }
            ToolbarItemGroup(placement: .bottomBar) { selectionActions(items) }
            #else
            ToolbarItemGroup { selectionActions(items); Button("Concluir") { router.endSelecting() } }
            #endif
        } else {
            if case .collection(let id) = scope, let c = app.library.collection(id), !c.isSmart {
                ToolbarItem(placement: .primaryAction) {
                    Button(c.isShared ? "Pessoas" : "Compartilhar coleção", systemImage: c.isShared ? "person.2.fill" : "person.badge.plus") { router.sheet = .shareCollection(id) }
                }
            }
            if scope == .trash {
                ToolbarItem(placement: .primaryAction) { Button("Esvaziar") { confirmsEmptying = true }.disabled(items.isEmpty) }
            } else {
                ToolbarItem(placement: .primaryAction) { Button("Adicionar", systemImage: "plus") { router.sheet = .add(text: nil) }.keyboardShortcut("n") }
            }
            ToolbarItem(placement: .primaryAction) { ViewMenu(scope: scope) }
        }
    }

    @ViewBuilder private func selectionActions(_ items: [Item]) -> some View {
        let chosen = items.filter { app.router.selection.contains($0.id) }
        Menu("Coleções", systemImage: "square.stack") { CollectionPicker(items: chosen) }.disabled(chosen.isEmpty)
        Button("Favoritar", systemImage: "heart") { app.library.update(chosen) { $0.isFavorite = true }; app.router.endSelecting() }.disabled(chosen.isEmpty)
        if scope == .trash {
            Button("Devolver", systemImage: "arrow.uturn.backward") { app.library.restore(chosen); app.router.endSelecting() }.disabled(chosen.isEmpty)
        } else {
            Button("Arquivar", systemImage: "archivebox") { app.archive(chosen); app.router.endSelecting() }.disabled(chosen.isEmpty)
            Button("Lixo", systemImage: "trash", role: .destructive) { app.trash(chosen); app.router.endSelecting() }.disabled(chosen.isEmpty)
        }
    }
}

struct ViewMenu: View {
    let scope: LibraryScope
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var prefs = app.preferences
        Menu("Mais", systemImage: "ellipsis") {
            Button("Selecionar", systemImage: "checkmark.circle") { withAnimation(Motion.quick) { app.router.beginSelecting() } }
            Button("Redescobrir", systemImage: "arrow.counterclockwise") { app.router.sheet = .rediscover }
            Button("Perguntar", systemImage: "text.bubble") { app.router.sheet = .ask(nil) }
            Divider()
            Menu("Exibição", systemImage: "square.grid.2x2") {
                Picker("Exibir como", selection: $prefs.layout) {
                    Label("Objetos", systemImage: "square.grid.2x2").tag(LibraryLayout.objects)
                    Label("Lista", systemImage: "list.bullet").tag(LibraryLayout.list)
                }
                .pickerStyle(.inline)
                Picker("Ordenar por", selection: $prefs.sort) { ForEach(LibrarySort.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline)
            }
            if app.router.isCompact {
                Button("Catálogos", systemImage: "rectangle.stack.badge.plus") { app.router.openCatalog(scope.catalog) }
                Divider()
                Button("Favoritos", systemImage: "heart") { app.router.show(.favorites) }
                Button("Para depois", systemImage: "clock") { app.router.show(.later) }
                Button("Arquivo", systemImage: "archivebox") { app.router.show(.archive) }
                Button("Lixo", systemImage: "trash") { app.router.show(.trash) }
                Divider()
                Button("Carteirinha", systemImage: "person.text.rectangle") { app.router.sheet = .libraryCard }
                Button("Ajustes", systemImage: "gearshape") { app.router.sheet = .settings }
            }
        }
    }
}

struct LibraryContent: View {
    let scope: LibraryScope
    let items: [Item]
    let all: [Item]
    @Binding var kind: ItemKind?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    @State private var pinch = 0

    var body: some View {
        let margin: CGFloat = width > 700 ? 28 : 16
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if showsKinds { KindStrip(items: all, kind: $kind).padding(.horizontal, -margin).contentMargins(.horizontal, margin, for: .scrollContent) }
                if items.isEmpty { empty } else if app.preferences.layout == .list {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { i in ItemRow(item: i); if i.id != items.last?.id { Divider().padding(.leading, 72) } }
                    }
                } else if width > 0 {
                    Masonry(items: items, width: width - margin * 2, columns: columns, spacing: width > 700 ? 24 : 18)
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(macOS)
            .animation(Motion.settle, value: app.preferences.layout)
            #endif
        }
        .fadesUnderToolbar()
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .refreshable { await app.sync.syncNow() }
        #if os(iOS)
        .simultaneousGesture(MagnifyGesture().onChanged { g in
            let step = g.magnification > 1.35 ? 1 : g.magnification < 0.72 ? -1 : 0
            guard step != pinch else { return }
            pinch = step
            let next = min(1, max(-1, app.preferences.density + step))
            if step != 0, next != app.preferences.density { withAnimation(Motion.settle) { app.preferences.density = next }; Haptic.tick.play() }
        }.onEnded { _ in pinch = 0 })
        #endif
    }

    private var showsKinds: Bool {
        guard Set(all.map(\.kindRaw)).count > 1 else { return false }
        switch scope { case .all: return app.router.isCompact; case .collection, .favorites, .later, .tag: return true; default: return false }
    }

    private var columns: Int {
        var target: CGFloat = width > 700 ? 206 : 172
        target *= [0.74, 1, 1.45][app.preferences.density + 1]
        if typeSize.isAccessibilitySize { target *= 1.6 }
        return max(1, Int(((width - 32) / target).rounded(width > 700 ? .down : .toNearestOrAwayFromZero)))
    }

    @ViewBuilder private var empty: some View {
        Group {
            switch scope {
            case .all:
                EmptyShelf(kind: .music, title: String(localized: "Sua estante está vazia"), message: String(localized: "Cole um link, escreva uma nota ou compartilhe algo de outro app. O Acervo descobre o que é e arruma sozinho.")) {
                    VStack(spacing: 10) {
                        Button("Adicionar") { app.router.sheet = .add(text: nil) }.buttonStyle(.glassProminent).tint(Ink.accentFill)
                        Button("Explorar catálogos") { app.router.openCatalog() }.buttonStyle(.glass)
                    }
                    .controlSize(.large)
                }
            case .favorites: EmptyShelf(kind: .image, title: String(localized: "Nenhum favorito ainda"), message: String(localized: "Toque e segure um item e escolha Favoritar para encontrá-lo aqui."))
            case .later: EmptyShelf(kind: .article, title: String(localized: "Nada na fila"), message: String(localized: "Marque leituras e vídeos como Para depois. Eles saem daqui quando você termina."))
            case .collection: EmptyShelf(kind: .link, title: String(localized: "Coleção vazia"), message: String(localized: "Arraste itens para cá ou use Coleções no menu de qualquer item."))
            case .archive: EmptyShelf(kind: .code, title: String(localized: "Arquivo vazio"), message: String(localized: "Itens arquivados saem da biblioteca, mas continuam aparecendo na busca."))
            case .trash: EmptyShelf(kind: .note, title: String(localized: "Lixo vazio"), message: String(localized: "O que você apagar fica aqui por 30 dias."))
            case .kind(let k) where Catalog(kind: k) != nil:
                EmptyShelf(kind: k, title: String(localized: "Nada por aqui"), message: String(localized: "Quando você guardar algo assim, vai aparecer aqui.")) {
                    Button("Procurar nos catálogos") { app.router.openCatalog(Catalog(kind: k)) }.buttonStyle(.glass).controlSize(.large)
                }
            default: EmptyShelf(title: String(localized: "Nada por aqui"), message: String(localized: "Quando você guardar algo assim, vai aparecer aqui."))
            }
        }
        .padding(.top, 60)
    }
}

struct KindStrip: View {
    let items: [Item]
    @Binding var kind: ItemKind?

    var body: some View {
        let present = Set(items.map(\.kindRaw))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil)
                ForEach(ItemKind.allCases.filter { present.contains($0.rawValue) }) { chip($0) }
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ k: ItemKind?) -> some View {
        Button { withAnimation(Motion.quick) { kind = k }; Haptic.tick.play() } label: { Chip(k?.pluralTitle ?? String(localized: "Tudo"), symbol: k?.symbol, isOn: kind == k) }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(kind == k ? .isSelected : [])
    }
}
