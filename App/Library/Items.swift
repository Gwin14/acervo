import AcervoDesign
import AcervoKit
import CoreTransferable
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

nonisolated extension UTType { static let acervoItem = UTType(exportedAs: "br.dev.fabiosantos.acervo.item") }

/// Dragging a card moves the item inside the app and the link outside it.
nonisolated struct ItemDrag: Codable, Transferable {
    var id: UUID
    var title: String
    var url: URL?

    @MainActor init(_ item: Item) { id = item.id; title = item.displayTitle; url = item.url }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .acervoItem)
        ProxyRepresentation { d in d.url ?? URL(string: "acervo://item/\(d.id.uuidString)")! }
    }
}

/// Runs the right query for a scope and hands over the result.
struct ItemsQuery<Content: View>: View {
    @Query private var items: [Item]
    @Query private var collections: [ItemCollection]
    let scope: LibraryScope
    let content: ([Item]) -> Content

    init(_ scope: LibraryScope, sort: LibrarySort, @ViewBuilder content: @escaping ([Item]) -> Content) {
        self.scope = scope
        self.content = content
        let filter: Predicate<Item>
        switch scope {
        case .all: filter = #Predicate { $0.deletedAt == nil && !$0.isArchived }
        case .favorites: filter = #Predicate { $0.deletedAt == nil && $0.isFavorite }
        case .later: filter = #Predicate { $0.deletedAt == nil && $0.isLater }
        case .archive: filter = #Predicate { $0.deletedAt == nil && $0.isArchived }
        case .trash: filter = #Predicate { $0.deletedAt != nil }
        case .kind(let k): let raw = k.rawValue; filter = #Predicate { $0.deletedAt == nil && !$0.isArchived && $0.kindRaw == raw }
        case .tag(let t): let token = JoinedKeys.token(t); filter = #Predicate { $0.deletedAt == nil && $0.tagsJoined.contains(token) }
        case .collection(let id):
            // Smart collections have no members, only a rule, so they look at everything.
            let token = JoinedKeys.token(id.uuidString)
            let isSmart = AppModel.shared.library.collection(id)?.isSmart ?? false
            filter = isSmart ? #Predicate { $0.deletedAt == nil } : #Predicate { $0.deletedAt == nil && $0.collectionKeys.contains(token) }
        }
        let order: [SortDescriptor<Item>] = switch sort {
        case .newest: [SortDescriptor(\.createdAt, order: .reverse)]
        case .oldest: [SortDescriptor(\.createdAt)]
        case .title: [SortDescriptor(\.title, comparator: .localizedStandard)]
        case .recentlyOpened: [SortDescriptor(\.openedAt, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
        }
        _items = Query(filter: filter, sort: order, animation: Motion.settle)
        _collections = Query()
    }

    var body: some View {
        if case .collection(let id) = scope, let rule = collections.first(where: { $0.id == id })?.rule { content(items.filter { rule.matches($0) }) } else { content(items) }
    }
}

/// Lazy columns balanced by the expected height of each object.
struct Masonry: View {
    let items: [Item]
    let width: CGFloat
    let columns: Int
    let spacing: CGFloat

    var body: some View {
        let cell = max(60, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let split = distribute(cell)
        HStack(alignment: .top, spacing: spacing) {
            ForEach(split.indices, id: \.self) { c in
                LazyVStack(spacing: spacing + 6) {
                    ForEach(split[c]) { ItemCell(item: $0, width: cell).transition(.scale(scale: 0.95).combined(with: .opacity)) }
                }
                .frame(width: cell)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private func distribute(_ cell: CGFloat) -> [[Item]] {
        var out = Array(repeating: [Item](), count: columns), heights = Array(repeating: CGFloat(0), count: columns)
        for i in items {
            let m = CardModel(estimating: i)
            let h = ObjectMetrics.ratio(m) * cell + (m.kind.printsOwnTitle ? 0 : 52) + spacing + 6
            // Ties go left, so reading order survives.
            let c = heights.indices.min { heights[$0] < heights[$1] - 1 } ?? 0
            out[c].append(i)
            heights[c] += h
        }
        return out
    }
}

struct ItemCell: View {
    let item: Item
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @Environment(\.zoomSpace) private var zoom
    @State private var thud = 0
    #if os(macOS)
    @Environment(Desk.self) private var desk: Desk?
    @Environment(\.deskLayer) private var layer
    private var isAway: Bool { desk?.lifted.contains(Desk.Key(layer: layer, id: item.id)) == true }
    #else
    private var isAway: Bool { false }
    #endif

    var body: some View {
        let router = app.router
        let isSelected = router.selection.contains(item.id)
        Button {
            if router.isSelecting {
                if isSelected { router.selection.remove(item.id) } else { router.selection.insert(item.id) }
                Haptic.tick.play()
            } else { router.push(.item(item.id)) }
        } label: {
            ObjectCard(CardModel.cached(item), width: width, isPlaying: app.player.isPlaying(item.id), isAway: isAway)
                .modifier(Thud(trigger: thud))
                .opacity(router.isSelecting && !isSelected ? 0.55 : 1)
        }
        .buttonStyle(PressStyle())
        .overlay(alignment: .topLeading) {
            if router.isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title2).symbolRenderingMode(.palette)
                    .foregroundStyle(isSelected ? .white : .secondary, isSelected ? Ink.accentFill : .clear)
                    .padding(8).allowsHitTesting(false)
            }
        }
        .overlay {
            if app.freshArrival == item.id {
                StampLanding(diameter: min(110, width * 0.56)) { thud += 1; Haptic.stamp.play() }
                    .allowsHitTesting(false)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .zoomSource(item.id, zoom)
        .shelfSpot(item.id)
        .contextMenu { ItemMenu(items: [item]) }
        .draggable(ItemDrag(item)) { ObjectView(CardModel.cached(item), width: 120).padding(8) }
        .accessibilityValue(isSelected ? Text("Selecionado") : Text(verbatim: ""))
        .accessibilityIdentifier("item")
    }
}

struct ItemRow: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @Environment(\.zoomSpace) private var zoom

    var body: some View {
        let card = CardModel.cached(item)
        let selected = app.router.selection.contains(item.id)
        Button {
            if app.router.isSelecting { if selected { app.router.selection.remove(item.id) } else { app.router.selection.insert(item.id) } } else { app.router.push(.item(item.id)) }
        } label: {
            HStack(spacing: 14) {
                if app.router.isSelecting { Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Ink.accent : .secondary).font(.title3) }
                ObjectThumb(card, side: 58).shelfSpot(item.id, isThumb: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).font(.body.weight(.medium)).lineLimit(2)
                    Text(item.summary.nilIfBlank ?? card.subtitle.nilIfBlank ?? card.siteLabel).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) {
                    Text(item.createdAt, format: .dateTime.day().month(.abbreviated)).font(.caption).foregroundStyle(Ink.quiet).monospacedDigit()
                    if item.isFavorite { Image(systemName: "heart.fill").font(.caption).foregroundStyle(Ink.accent) }
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .rowHover()
        }
        .buttonStyle(.plain)
        .zoomSource(item.id, zoom)
        .contextMenu { ItemMenu(items: [item]) }
        .draggable(ItemDrag(item))
    }
}

/// The object shrunk to fit a square, for rows and pickers.
struct ObjectThumb: View {
    let card: CardModel
    let side: CGFloat
    init(_ card: CardModel, side: CGFloat) { self.card = card; self.side = side }

    var body: some View {
        let ratio = ObjectMetrics.ratio(card)
        let base: CGFloat = 150, scale = side / (base * max(1, ratio))
        ObjectView(card, width: base).frame(width: base, height: base * ratio, alignment: .top).scaleEffect(scale).frame(width: side, height: side).accessibilityHidden(true)
    }
}

// MARK: Menus

struct ItemMenu: View {
    let items: [Item]
    @Environment(AppModel.self) private var app

    var body: some View {
        if let one = items.first, items.count == 1 {
            if one.isInTrash {
                Button("Devolver à biblioteca", systemImage: "arrow.uturn.backward") { app.library.restore(items) }
                Button("Apagar para sempre", systemImage: "trash", role: .destructive) { app.library.deleteForever(items) }
            } else {
                Button(one.kind.openVerb, systemImage: one.kind == .music || one.kind == .podcast ? "play" : "arrow.up.forward") { app.open(one) }
                if one.url != nil { Button("Abrir página original", systemImage: "safari") { app.openOriginal(one) } }
                Divider()
                Button(one.isFavorite ? "Tirar dos favoritos" : "Favoritar", systemImage: one.isFavorite ? "heart.slash" : "heart") { app.library.toggleFavorite(one); Haptic.tick.play() }
                Button(one.isLater ? "Tirar de Para depois" : "Para depois", systemImage: "clock") { app.library.toggleLater(one); Haptic.tick.play() }
                Menu("Coleções", systemImage: "square.stack") { CollectionPicker(items: items) }
                if let url = one.url {
                    ShareLink(item: url, preview: SharePreview(one.displayTitle))
                    Button("Copiar link", systemImage: "doc.on.doc") { Clipboard.copy(url.absoluteString); app.show(Toast(text: String(localized: "Link copiado"))) }
                }
                if !app.router.isSelecting { Button("Selecionar", systemImage: "checkmark.circle") { app.router.beginSelecting(with: one.id) } }
                Divider()
                Button(one.isArchived ? "Desarquivar" : "Arquivar", systemImage: "archivebox") { one.isArchived ? app.library.setArchived(items, false) : app.archive(items) }
                Button("Mover para o Lixo", systemImage: "trash", role: .destructive) { app.trash(items) }
            }
        }
    }
}

enum Clipboard {
    static func copy(_ s: String) {
        #if os(iOS)
        UIPasteboard.general.string = s
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #endif
        Haptic.tick.play()
    }
}

/// Menu entries that toggle membership.
struct CollectionPicker: View {
    let items: [Item]
    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(app.library.collections().filter { !$0.isSmart }) { c in
            let isIn = !items.isEmpty && items.allSatisfy { $0.collectionIDs.contains(c.id) }
            Button {
                if isIn { app.library.remove(items, from: c) } else { app.library.add(items, to: c); Haptic.success.play() }
            } label: {
                Label(c.name, systemImage: isIn ? "checkmark" : c.symbol)
            }
        }
        Divider()
        Button("Nova coleção", systemImage: "plus") { app.router.selection = Set(items.map(\.id)); app.router.sheet = .editCollection(nil) }
    }
}

// MARK: Drops

/// Takes links, text, pictures and files dropped anywhere on the library.
struct AcceptsDrops: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Ink.accent, lineWidth: 3).padding(6).allowsHitTesting(false).transition(.opacity)
                }
            }
            .onDrop(of: [.url, .image, .plainText, .fileURL], isTargeted: $isTargeted.animation(Motion.quick)) { providers in
                guard !providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.acervoItem.identifier) }) else { return false }
                Task { for p in providers { await DropReader.save(p, into: app) } }
                return true
            }
    }
}

enum DropReader {
    static func save(_ p: NSItemProvider, into app: AppModel) async {
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let url = await url(p, .fileURL), url.isFileURL {
            let type = UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .image) == true, let data = try? Data(contentsOf: url) { app.save(Capture(title: url.deletingPathExtension().lastPathComponent), image: data) } else { app.readImport(url) }
        } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let url = await url(p, .url) {
            app.save(Capture(url: url, title: p.suggestedName))
        } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier), let data = await data(p, .image) {
            app.save(Capture(title: p.suggestedName), image: data)
        } else if let data = await data(p, .utf8PlainText), let s = String(data: data, encoding: .utf8) {
            app.save(text: s)
        }
    }

    private static func url(_ p: NSItemProvider, _ type: UTType) async -> URL? {
        guard let d = await data(p, type), let s = String(data: d, encoding: .utf8) else { return nil }
        return URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func data(_ p: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { c in
            _ = p.loadDataRepresentation(for: type) { d, _ in c.resume(returning: d) }
        }
    }
}
