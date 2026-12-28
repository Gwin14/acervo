import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

/// Finds things out in the world and shelves them without leaving the app.
@Observable
final class CatalogModel {
    enum Phase: Equatable { case loading, ready, empty, offline, busy, failed }

    var catalog: Catalog
    var text: String
    private(set) var phase = Phase.loading
    private(set) var entries: [CatalogEntry] = []
    /// What is on screen: today's chart, or answers to these words.
    private(set) var shownText = ""
    /// Entry to library item, for everything the person already has.
    private(set) var saved: [UUID: UUID] = [:]

    private static var memory: [String: [CatalogEntry]] = [:]

    init(_ q: CatalogQuery) {
        catalog = q.catalog ?? UserDefaults.standard.string(forKey: "catalog.last").flatMap(Catalog.init(rawValue:)) ?? .music
        text = q.text
    }

    var request: String { "\(catalog.rawValue)|\(text.trimmingCharacters(in: .whitespaces).folded)" }

    func load(_ library: Library) async {
        let c = catalog, term = text.trimmingCharacters(in: .whitespaces), key = request
        UserDefaults.standard.set(c.rawValue, forKey: "catalog.last")
        if let known = Self.memory[key] { show(known, term, library); return }
        if entries.isEmpty || entries.first?.catalog != c { withAnimation(Motion.quick) { entries = []; phase = .loading } }
        // Typing waits a little, choosing a catalog does not.
        if !term.isEmpty { try? await Task.sleep(for: .milliseconds([.movies, .games, .series, .articles].contains(c) ? 380 : 300)) }
        guard !Task.isCancelled else { return }
        do {
            let found = term.isEmpty ? try await CatalogSearch.shared.chart(c) : try await CatalogSearch.shared.search(term, in: c)
            guard !Task.isCancelled, key == request else { return }
            Self.memory[key] = found
            show(found, term, library)
        } catch {
            guard !Task.isCancelled, key == request else { return }
            let busy = if case HTTPError.status(let s) = error { s == 429 || s == 403 } else { false }
            withAnimation(Motion.quick) { entries = []; phase = !NetworkStatus.shared.isOnline ? .offline : busy ? .busy : .failed }
        }
    }

    private func show(_ found: [CatalogEntry], _ term: String, _ library: Library) {
        saved = library.matches(found)
        withAnimation(Motion.quick) { entries = found; shownText = term; phase = found.isEmpty ? .empty : .ready }
    }

    func refresh(_ library: Library) { saved = library.matches(entries) }
}

struct CatalogView: View {
    /// Closes the sheet it lives in. Without it the catalog is a page of the window.
    var close: (() -> Void)?
    @State private var model: CatalogModel
    @State private var shelf: UUID?
    @State private var isLater = false
    @State private var width: CGFloat = 0
    @State private var attempt = 0
    @Environment(\.isCovered) private var isCovered
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    init(query: CatalogQuery, shelf: UUID? = nil, isLater: Bool = false, close: (() -> Void)? = nil) {
        _model = State(initialValue: CatalogModel(query))
        _shelf = State(initialValue: shelf)
        _isLater = State(initialValue: isLater)
        self.close = close
    }

    var body: some View {
        let margin: CGFloat = width > 700 ? 28 : 16
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                strip.padding(.horizontal, -margin).contentMargins(.horizontal, margin, for: .scrollContent)
                switch model.phase {
                case .loading: grid(margin) { ForEach(0..<12, id: \.self) { _ in CatalogGhost(catalog: model.catalog, width: cell(margin)) } }
                case .ready:
                    if model.shownText.isEmpty { SectionTitle(chartTitle).padding(.bottom, -4) }
                    grid(margin) {
                        ForEach(model.entries) { e in
                            CatalogCell(entry: e, itemID: model.saved[e.id], width: cell(margin), add: { add(e, cover: $0) }, open: open) { model.refresh(app.library) }
                                .transition(.opacity)
                        }
                    }
                    Link(destination: model.catalog.source.url) { Text("Informações de \(model.catalog.source.name)") }
                        .font(.footnote).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 44)
                case .empty: nothing
                case .offline: trouble(String(localized: "Sem internet"), String(localized: "Os catálogos ficam na rede. Sua biblioteca continua toda aqui."))
                case .busy: trouble(String(localized: "Muitas buscas seguidas"), String(localized: "O catálogo pediu uma pausa. Tente de novo em meio minuto."))
                case .failed: trouble(String(localized: "O catálogo não respondeu"), String(localized: "Pode ser a conexão ou o site deles. Tente de novo."))
                }
            }
            .padding(.horizontal, margin).padding(.top, 8).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fadesUnderToolbar()
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .scrollDismissesKeyboard(.immediately)
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle(String(localized: "Catálogos"))
        .modifier(CatalogTitle(isSheet: close != nil))
        .searchable(text: $model.text, placement: placement, prompt: Text(prompt))
        .autocorrectionDisabled()
        .toolbar { if !isCovered { toolbar } }
        .onChange(of: model.text) { if isCovered { app.router.popToRoot() } }
        .task(id: "\(model.request)#\(attempt)") { await model.load(app.library) }
        .onChange(of: app.library.lastArrival?.date) { model.refresh(app.library) }
        .onAppear { model.refresh(app.library) }
    }

    // MARK: Pieces

    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Catalog.allCases) { c in
                        Button { model.catalog = c; Haptic.tick.play() } label: { Chip(c.title, symbol: c.symbol, isOn: model.catalog == c) }
                            .buttonStyle(PressStyle())
                            .accessibilityAddTraits(model.catalog == c ? .isSelected : [])
                            .id(c)
                    }
                }
            }
            .scrollClipDisabled()
            .onAppear { reader.scrollTo(model.catalog, anchor: .center) }
            .onChange(of: model.catalog) { _, c in withAnimation(Motion.settle) { reader.scrollTo(c, anchor: .center) } }
        }
    }

    /// Everything stands on the same line, like things on a shelf do.
    private func grid(_ margin: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell(margin)), spacing: gap, alignment: [.articles, .code].contains(model.catalog) ? .top : .bottom), count: columns), alignment: .leading, spacing: gap + 6, content: content)
            .opacity(width > 0 ? 1 : 0)
    }

    private var gap: CGFloat { width > 700 ? 24 : 18 }

    private var columns: Int {
        let target: CGFloat = (width > 700 ? 186 : 160) * (typeSize.isAccessibilitySize ? 1.7 : 1) * (model.catalog.kind.printsOwnTitle ? 1.2 : 1)
        return max(1, Int(((width - 32) / target).rounded(width > 700 ? .down : .toNearestOrAwayFromZero)))
    }

    private func cell(_ margin: CGFloat) -> CGFloat { max(60, (width - margin * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)) }

    private var placement: SearchFieldPlacement {
        #if os(iOS)
        if app.router.isCompact { return .navigationBarDrawer(displayMode: .always) }
        #endif
        return .automatic
    }

    private var prompt: String {
        switch model.catalog {
        case .music: String(localized: "Álbum, música ou artista")
        case .books: String(localized: "Título ou autor")
        case .movies: String(localized: "Filme ou direção")
        case .series: String(localized: "Nome da série")
        case .games: String(localized: "Nome do jogo")
        case .podcasts: String(localized: "Nome do podcast")
        case .articles: String(localized: "Qualquer assunto")
        case .code: String(localized: "Projeto ou assunto")
        }
    }

    private var chartTitle: LocalizedStringKey {
        switch model.catalog {
        case .music: "Mais tocados hoje"
        case .books: "Livros mais vendidos"
        case .movies: "Filmes em alta"
        case .series: "Séries mais bem avaliadas"
        case .games: "Jogos mais vendidos"
        case .podcasts: "Podcasts mais ouvidos"
        case .articles: "Verbetes mais lidos"
        case .code: "Projetos novos com mais estrelas"
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Toggle("Marcar para depois", systemImage: "clock", isOn: $isLater)
                Picker("Guardar em", selection: $shelf) {
                    Text("Só na biblioteca").tag(UUID?.none)
                    ForEach(app.library.collections().filter { !$0.isSmart }) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Onde guardar", systemImage: shelf != nil ? "square.stack.fill" : isLater ? "clock.fill" : "square.stack")
            }
            .help(Text("Onde guardar o que você escolher aqui"))
        }
        if let close { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark", action: close) } }
    }

    private var nothing: some View {
        let other: Catalog? = model.catalog == .movies ? .series : model.catalog == .series ? .movies : nil
        return EmptyShelf(kind: model.catalog.kind, title: String(localized: "Nada com “\(model.shownText)”"), message: String(localized: "Confira a grafia ou procure em outro catálogo.")) {
            if let other { Button("Procurar em \(other.title)") { model.catalog = other }.buttonStyle(.glass).controlSize(.large) }
        }
        .padding(.top, 30)
    }

    private func trouble(_ title: String, _ message: String) -> some View {
        EmptyShelf(kind: model.catalog.kind, title: title, message: message) {
            Button("Tentar de novo") { attempt += 1 }.buttonStyle(.glass).controlSize(.large)
        }
        .padding(.top, 30)
    }

    // MARK: Actions

    private func add(_ e: CatalogEntry, cover: CGImage?) {
        app.library.save(e, cover: cover.flatMap { CoverImage.jpeg($0) }, to: shelf, isLater: isLater)
        model.refresh(app.library)
    }

    private func open(_ id: UUID) {
        if close != nil { app.router.reveal(id) } else { app.router.push(.item(id)) }
    }
}

private struct CatalogTitle: ViewModifier {
    let isSheet: Bool
    func body(content: Content) -> some View { if isSheet { content.inlineTitle() } else { content.largeTitle() } }
}

/// The catalog on its own, for iPhone.
struct CatalogSheet: View {
    let query: CatalogQuery
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { CatalogView(query: query) { dismiss() } } }
}

extension LibraryScope {
    var catalog: Catalog? { if case .kind(let k) = self { Catalog(kind: k) } else { nil } }
}

// MARK: - One thing on the shelf

struct CatalogCell: View {
    let entry: CatalogEntry
    let itemID: UUID?
    let width: CGFloat
    let add: (CGImage?) -> Void
    let open: (UUID) -> Void
    let changed: () -> Void
    @Environment(AppModel.self) private var app
    @State private var aspect: Double?
    @State private var palette: [HexColor] = []
    @State private var stampsNow = false
    private static let nowhere = UUID()
    #if os(macOS)
    @Environment(Desk.self) private var desk: Desk?
    @Environment(\.deskLayer) private var layer
    private var isAway: Bool { itemID.map { desk?.lifted.contains(Desk.Key(layer: layer, id: $0)) == true } ?? false }
    #else
    private var isAway: Bool { false }
    #endif
    @State private var thud = 0
    @ScaledMetric(relativeTo: .footnote) private var captionHeight = 68

    var body: some View {
        let item = itemID.flatMap(app.library.item), card = card, prints = card.kind.printsOwnTitle
        VStack(alignment: .leading, spacing: 9) {
            Button { item.map { open($0.id) } ?? keep() } label: {
                ObjectView(card, width: width)
                    .opacity(isAway ? 0 : 1)
                    .modifier(Thud(trigger: thud))
                    .overlay {
                        if stampsNow { StampLanding(diameter: stamp) { thud += 1; Haptic.stamp.play() } } else if let item { DateStamp(date: item.createdAt, diameter: stamp, isSeal: true) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .modifier(HoverLift())
            .shelfSpot(itemID ?? Self.nowhere)
            HStack(alignment: .top, spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    if !prints { Text(entry.title).font(.footnote.weight(.medium)).lineLimit(2) }
                    if entry.catalog != .podcasts, entry.catalog != .code, let s = entry.found.subtitle?.nilIfBlank { Text(s).font(.caption).foregroundStyle(Ink.quiet).lineLimit(1) }
                    if !prints, entry.catalog != .games, let d = entry.detail { Text(d).font(.caption).foregroundStyle(Ink.quiet).lineLimit(1).monospacedDigit() }
                }
                // Every caption takes the same room, or the shelf above it would not be straight.
                .frame(minHeight: prints ? 24 : captionHeight, alignment: .top)
                Spacer(minLength: 0)
                action(item)
            }
            .padding(.leading, 2)
        }
        .frame(width: width, alignment: .leading)
        .task(id: entry.id) { await loadCover() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([entry.title, entry.found.subtitle ?? "", entry.detail ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityValue(item == nil ? Text(verbatim: "") : Text("Guardado"))
        .accessibilityHint(item == nil ? Text("Guarda na biblioteca") : Text("Abre o item"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { item.map { open($0.id) } ?? keep() }
        .accessibilityIdentifier("catalogEntry")
        .contextMenu { if let item { menu(item) } else { Button("Guardar", systemImage: "plus") { keep() }; Button("Abrir página original", systemImage: "safari") { app.openLink(entry.found.url) } } }
        .onChange(of: itemID) { _, new in if new == nil { stampsNow = false } }
    }

    private var stamp: CGFloat { min(104, width * 0.54) }

    @ViewBuilder private func action(_ item: Item?) -> some View {
        Group {
            if let item {
                Menu { menu(item) } label: { icon("checkmark.circle.fill") }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            } else {
                Button { keep() } label: { icon("plus.circle") }.buttonStyle(PressStyle(scale: 0.88))
            }
        }
        .padding(.top, -10).padding(.trailing, -10)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 22)).foregroundStyle(Ink.accent).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    @ViewBuilder private func menu(_ item: Item) -> some View {
        Button("Abrir no Acervo", systemImage: "arrow.up.forward") { open(item.id) }
        Button(item.isLater ? "Tirar de Para depois" : "Para depois", systemImage: "clock") { app.library.toggleLater(item); Haptic.tick.play() }
        Menu("Coleções", systemImage: "square.stack") { CollectionPicker(items: [item]) }
        Divider()
        Button("Tirar da biblioteca", systemImage: "trash", role: .destructive) { app.library.moveToTrash([item]); Haptic.soft.play(); withAnimation(Motion.quick) { changed() } }
    }

    private func keep() {
        guard itemID == nil else { return }
        stampsNow = true
        add(CoverCache.shared.image(for: entry.id))
    }

    private var card: CardModel {
        let f = entry.found
        var meta = f.meta
        // The label of a cartridge says where it runs, or when it came out while that is unknown.
        if entry.catalog == .games, meta.platform == nil { meta.platform = entry.detail }
        return CardModel(id: entry.id, kind: entry.catalog.kind, title: entry.title, subtitle: f.subtitle ?? "", site: f.siteName ?? "", host: URLNormalizer.displayHost(f.url),
                         excerpt: f.excerpt ?? "", palette: palette, aspect: aspect ?? 0, hasCover: aspect != nil, iconURL: f.iconURL, meta: meta)
    }

    private func loadCover() async {
        for url in entry.previews {
            guard let image = await RemoteImages.shared.image(url, maxPixel: 760), !Task.isCancelled else { continue }
            CoverCache.shared.adopt(image, for: entry.id)
            withAnimation(Motion.quick) { palette = CoverImage.palette(of: image); aspect = Double(image.width) / Double(image.height) }
            return
        }
    }
}

/// The same shelf before the answers arrive.
struct CatalogGhost: View {
    let catalog: Catalog
    let width: CGFloat
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ObjectView(CardModel(kind: catalog.kind, title: " "), width: width).compositingGroup().grayscale(1).opacity(0.22)
            if !catalog.kind.printsOwnTitle {
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.1)).frame(width: width * 0.7, height: 11)
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.07)).frame(width: width * 0.45, height: 10)
                }
                .frame(height: 68, alignment: .top)
            }
        }
        .frame(width: width, alignment: .leading)
        .opacity(dim ? 0.55 : 1)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true } } }
        .accessibilityHidden(true)
    }
}

/// Things rise a little under the pointer.
struct HoverLift: ViewModifier {
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.scaleEffect(over && !reduceMotion ? 1.02 : 1).offset(y: over && !reduceMotion ? -3 : 0).onHover { on in withAnimation(Motion.lively) { over = on } }
    }
}
