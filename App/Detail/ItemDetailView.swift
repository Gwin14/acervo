import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Query private var found: [Item]
    #if os(macOS)
    @Environment(AppModel.self) private var app
    #else
    @Environment(\.dismiss) private var dismiss
    #endif

    init(id: UUID) { _found = Query(filter: #Predicate<Item> { $0.id == id }) }

    var body: some View {
        if let item = found.first { ItemDetail(item: item) } else {
            ContentUnavailableView("Este item não está mais aqui", systemImage: "tray").onAppear { if found.isEmpty { leave() } }
        }
    }

    private func leave() {
        #if os(macOS)
        // There, dismissing would close the window.
        app.router.pop()
        #else
        dismiss()
        #endif
    }
}

struct ItemDetail: View {
    @Environment(\.isCovered) private var isCovered
    #if os(macOS)
    @Environment(Desk.self) private var desk: Desk?
    #endif
    @Bindable var item: Item
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var size = CGSize.zero

    var body: some View {
        #if os(macOS)
        // The page is as large as the desk it lands on, so its object knows where to go from the first frame.
        let size = size == .zero ? desk?.size ?? .zero : size
        #endif
        let width = size.width
        let wide = width > 860
        Group {
            if wide {
                HStack(spacing: 0) {
                    Stage(item: item, width: min(400, width * 0.32)).frame(width: width * 0.46).frame(maxHeight: .infinity).zIndex(1)
                    ScrollView { info.comesAlong(.text).padding(.vertical, 36).padding(.trailing, 44).padding(.leading, 12).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading) }.fadesUnderToolbar().frame(minWidth: 0, maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        Stage(item: item, width: stageWidth(size)).padding(.top, 14).padding(.bottom, 34)
                        info.comesAlong(.text).padding(.horizontal, 20).padding(.bottom, 48).frame(maxWidth: 640)
                    }
                    .frame(maxWidth: .infinity)
                }
                .fadesUnderToolbar()
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { self.size = $0 }
        .hidesTabBar(app.router.isCompact)
        .background(AmbientDesk(item.palette.first).ignoresSafeArea().comesAlong(.ground))
        #if os(macOS)
        .pageTitle(item.displayTitle)
        #else
        .navigationTitle("")
        #endif
        .inlineTitle()
        .toolbar { if !isCovered { toolbar } }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        // In the longer texts Return breaks the line, so there has to be another way out.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }.fontWeight(.semibold)
            }
        }
        #endif
        .onAppear { app.library.markOpened(item) }
    }

    /// Tall objects shrink so the title and the main action stay on the first screen.
    private func stageWidth(_ size: CGSize) -> CGFloat {
        let width = size.width
        let widest: CGFloat = switch item.kind {
        case .video, .podcast, .article, .social, .note, .link: min(width * 0.82, 400)
        case .movie: min(width * 0.6, 290)
        default: min(width * 0.68, 330)
        }
        let tallest = max(size.height, 480) * 0.46 / ObjectMetrics.ratio(CardModel.cached(item))
        return max(150, min(widest, tallest))
    }


    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(item.isFavorite ? "Tirar dos favoritos" : "Favoritar", systemImage: item.isFavorite ? "heart.fill" : "heart") { app.library.toggleFavorite(item); Haptic.tick.play() }
                .contentTransition(.symbolEffect(.replace))
            if let url = item.url { ShareLink(item: url, preview: SharePreview(item.displayTitle)) }
            Menu("Mais", systemImage: "ellipsis") {
                Button("Buscar informações de novo", systemImage: "arrow.clockwise") { app.library.enrich(item) }.disabled(item.url == nil)
                CoverPicker(item: item)
                if let url = item.url { Button("Copiar link", systemImage: "doc.on.doc") { Clipboard.copy(url.absoluteString); app.show(Toast(text: String(localized: "Link copiado"))) } }
                Divider()
                Button(item.isArchived ? "Desarquivar" : "Arquivar", systemImage: "archivebox") { item.isArchived ? app.library.setArchived([item], false) : app.archive([item]); app.router.pop() }
                if item.isInTrash {
                    Button("Devolver à biblioteca", systemImage: "arrow.uturn.backward") { app.library.restore([item]) }
                } else {
                    Button("Mover para o Lixo", systemImage: "trash", role: .destructive) { app.trash([item]); app.router.pop() }
                }
            }
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 30) {
            if isPost {
                PostHeading(item: item)
                BodySection(item: item)
            } else { heading }
            actions
            InsightSection(item: item)
            if let feed = item.podcastFeed { EpisodesSection(item: item, address: feed) }
            if item.kind == .note || (item.url == nil && item.kind == .code) { BodySection(item: item) }
            if !item.highlights.isEmpty { HighlightsSection(item: item) }
            TagsSection(item: item)
            ShelvesSection(item: item)
            RemarkSection(item: item)
            FactsSection(item: item)
        }
    }

    /// A post has an author and a text, not a title.
    private var isPost: Bool { item.kind == .social && !item.body.isEmpty }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            TitleField(item: item)
            if let s = item.subtitle.nilIfBlank ?? item.siteName.nilIfBlank { Text(s).font(.title3).foregroundStyle(Ink.quiet).textSelection(.enabled) }
            let facts = quickFacts
            if !facts.isEmpty {
                FlowLayout(spacing: 14) { ForEach(facts, id: \.1) { f in Label(f.1, systemImage: f.0).labelStyle(FactLabel()) } }.padding(.top, 6)
            }
        }
    }

    private var quickFacts: [(String, String)] {
        let m = item.meta
        var out: [(String, String)] = []
        if let p = m.price { out.append(("tag", p)) }
        if let y = m.year { out.append(("calendar", String(y))) }
        if let d = item.kind == .movie ? m.runtimeText : m.durationText { out.append(("clock", d)) }
        if let r = m.readingMinutes { out.append(("text.alignleft", String(localized: "\(r) min de leitura"))) }
        if let r = m.ratingText { out.append(("star.fill", m.ratingScale.map { String(localized: "\(r) de \($0.formatted())", comment: "Rating, as in 4 out of 5") } ?? r)) }
        if let p = m.pageCount { out.append(("book.pages", String(localized: "\(p) páginas"))) }
        if let t = m.trackCount, t > 1 { out.append(item.kind == .podcast ? ("waveform", String(localized: "\(t) episódios")) : ("music.note.list", String(localized: "\(t) faixas"))) }
        if let s = m.stars { out.append(("star", s.formatted(.number.notation(.compactName)))) }
        if let l = m.programmingLanguage { out.append(("chevron.left.forwardslash.chevron.right", l)) }
        return out
    }

    /// At accessibility sizes the main button takes a line of its own.
    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if item.url != nil {
                Button { app.open(item) } label: {
                    Label(primaryTitle, systemImage: primarySymbol).font(.headline).frame(maxWidth: .infinity, minHeight: 34).contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassProminent).tint(Ink.accentFill)
            }
            HStack(spacing: 10) {
                Button { app.library.toggleLater(item); Haptic.tick.play() } label: {
                    Label(item.isLater ? "Na fila" : "Para depois", systemImage: item.isLater ? "clock.fill" : "clock").labelStyle(.iconOnly).font(.headline).frame(minWidth: 34, minHeight: 34)
                }
                .buttonStyle(.glass)
                .help(Text("Para depois"))
                Button { app.router.sheet = .ask(item.id) } label: {
                    Label("Perguntar", systemImage: "text.bubble").labelStyle(.iconOnly).font(.headline).frame(minWidth: 34, minHeight: 34)
                }
                .buttonStyle(.glass)
                .help(Text("Perguntar sobre este item"))
            }
            if item.url == nil { Spacer(minLength: 0) }
        }
        .controlSize(.large)
    }

    private var plays: Bool { (item.kind == .music || item.kind == .podcast) && item.meta.audioURL != nil || item.podcastFeed != nil }
    private var primaryTitle: String {
        if plays { return app.player.isPlaying(item.id) ? String(localized: "Pausar") : item.meta.audioIsPreview == true ? String(localized: "Ouvir prévia") : String(localized: "Ouvir") }
        return item.progress > 0.02 && item.progress < 0.97 ? String(localized: "Continuar") : item.kind.openVerb
    }
    private var primarySymbol: String {
        if plays { return app.player.isPlaying(item.id) ? "pause.fill" : "play.fill" }
        return switch item.kind { case .video: "play.fill"; case .article: "book"; default: "arrow.up.forward" }
    }
}

/// A title may wrap, but it is a single line of text: Return confirms it.
struct TitleField: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var draft: String?
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Título", text: Binding { draft ?? item.title } set: { if $0 != draft ?? item.title { draft = $0 } }, prompt: Text(item.displayTitle), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.title.weight(.bold))
            .focused($focused)
            .submitLabel(.done)
            .onSubmit { focused = false }
            .onChange(of: draft) { confirm($0, $1) }
            .onChange(of: focused) { _, on in if !on { save() } }
            .onChange(of: phase) { _, now in if now != .active { save() } }
            .onDisappear(perform: save)
            .accessibilityAddTraits(.isHeader)
    }

    /// On the iPhone a field that wraps gets a line break from Return, and never submits.
    /// The break is let in and then taken out: refused at the binding, nothing would change and the field would keep it.
    private func confirm(_ old: String?, _ new: String?) {
        guard let new, new.contains(where: \.isNewline) else { return }
        let isReturn = new.count == (old ?? item.title).count + 1 || new.last?.isNewline == true
        draft = new.split(whereSeparator: \.isNewline).joined(separator: isReturn ? "" : " ")
        if isReturn { focused = false }
    }

    private func save() {
        guard let new = draft else { return }
        draft = nil
        app.library.rename(item, to: new.split(whereSeparator: \.isNewline).joined(separator: " "))
    }
}

/// Who wrote it, where and when.
struct PostHeading: View {
    let item: Item

    var body: some View {
        let name = item.subtitle.nilIfBlank ?? item.meta.handle ?? item.siteName
        HStack(spacing: 14) {
            PostageStamp(url: item.meta.avatarURL.flatMap(URL.init(string:)), name: name, width: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.title2.weight(.bold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(line(name)).font(.subheadline).foregroundStyle(Ink.quiet)
            }
            .textSelection(.enabled)
        }
    }

    private func line(_ name: String) -> String {
        let handle = item.meta.handle.flatMap { $0.trimmingPrefix("@") == name.trimmingPrefix("@") ? nil : $0 }
        return [handle, item.meta.network ?? item.siteName.nilIfBlank, item.meta.publishedAt?.formatted(date: .abbreviated, time: .omitted)].compactMap(\.self).joined(separator: " · ")
    }
}

struct FactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.imageScale(.small).foregroundStyle(Ink.quiet); configuration.title }.font(.subheadline).monospacedDigit()
    }
}

/// The object in the hand: drag to tilt, tap to use it.
struct Stage: View {
    let item: Item
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt = CGSize.zero
    @State private var opened = false
    @State private var swing = 0
    #if os(macOS)
    @Environment(\.arrival) private var arrival
    /// Under the pointer the object was half open. It closes on the way here, and stays closed on the way back.
    private var ajar: CGFloat { arrival.origin == nil || arrival.isLeaving ? 0 : 0.5 * (1 - arrival.progress) }
    private var isHome: Bool { arrival.isLeaving && arrival.progress == 0 }
    #else
    private let ajar: CGFloat = 0, isHome = false
    #endif

    var body: some View {
        let playing = app.player.isPlaying(item.id)
        ObjectView(CardModel(item), width: width, openness: openness(playing), isPlaying: playing, swing: swing)
            .rotation3DEffect(.degrees(Double(tilt.width) / 9), axis: (0, 1, 0), perspective: 0.6)
            .rotation3DEffect(.degrees(Double(-tilt.height) / 11), axis: (1, 0, 0), perspective: 0.6)
            .travels()
            .animation(Motion.lively, value: playing)
            .animation(Motion.settle, value: width)
            .contentShape(Rectangle())
            .onTapGesture { use() }
            .gesture(DragGesture(minimumDistance: 14)
                .onChanged { g in guard !reduceMotion else { return }; tilt = CGSize(width: rubber(g.translation.width), height: rubber(g.translation.height)) }
                .onEnded { _ in withAnimation(Motion.lively) { tilt = .zero } }, including: item.kind == .note ? .subviews : .all)
            .task { try? await Task.sleep(for: .milliseconds(450)); swing += 1 }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(item.kind.title), \(item.displayTitle)"))
            .accessibilityAddTraits(.isImage)
    }

    private func openness(_ playing: Bool) -> CGFloat {
        guard !isHome else { return playing ? 0.5 : 0 }
        return item.kind == .music ? max(ajar, playing ? 1 : opened ? 0.7 : 0.15) : opened ? 1 : ajar
    }

    private func rubber(_ v: CGFloat) -> CGFloat { let limit: CGFloat = 170; return limit * v / (limit + abs(v)) }

    private func use() {
        Haptic.soft.play()
        switch item.kind {
        case .music, .podcast: if item.meta.audioURL != nil || item.podcastFeed != nil { app.open(item) } else { withAnimation(Motion.lively) { opened.toggle() } }
        case .product: swing += 1
        case .article, .video: app.open(item)
        default: withAnimation(.spring(duration: 0.55, bounce: 0.12)) { opened.toggle() }
        }
    }
}

struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ t: LocalizedStringKey) { text = t }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

/// Summary written on device.
struct InsightSection: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @State private var isWriting = false

    var body: some View {
        let waiting = isWriting || app.library.working.contains(item.id)
        if waiting, item.summary.isEmpty {
            SkeletonLines(3)
        } else if let text = item.summary.nilIfBlank ?? (item.kind == .social && !item.body.isEmpty ? nil : item.excerpt.nilIfBlank) {
            VStack(alignment: .leading, spacing: 10) {
                Text(text).font(.body).lineSpacing(3).lineLimit(item.summary.isEmpty ? 6 : nil).textSelection(.enabled)
                if item.summary.isEmpty, Intelligence.isReady { Button("Resumir") { write() }.font(.subheadline.weight(.medium)).buttonStyle(.plain).foregroundStyle(Ink.accent) }
            }
            .contextMenu {
                Button("Copiar", systemImage: "doc.on.doc") { Clipboard.copy(text) }
                if Intelligence.isReady { Button("Escrever de novo", systemImage: "arrow.clockwise") { item.summary = ""; write() } }
            }
        } else if item.state == .failed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Esta página não respondeu. O link continua guardado.").foregroundStyle(Ink.quiet)
                Button("Tentar de novo") { app.library.enrich(item) }.buttonStyle(.plain).foregroundStyle(Ink.accent).font(.subheadline.weight(.medium))
            }
        }
    }

    private func write() {
        isWriting = true
        Task { await app.library.learn(about: item, addsTags: app.preferences.autoTags); isWriting = false }
    }
}

struct BodySection: View {
    @Bindable var item: Item
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if item.kind == .social {
                Text(item.body).font(.title3).lineSpacing(4).textSelection(.enabled)
            } else {
                TextField("Escreva aqui", text: $item.body, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(item.kind == .code ? .callout.monospaced() : .system(.body, design: .serif))
                    .lineSpacing(4)
                    .focused($focused)
                    .onChange(of: focused) { _, on in if !on { app.library.commit(item) } }
                    .padding(16)
                    .background(Ink.veil, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                if item.kind == .code { Button("Copiar código", systemImage: "doc.on.doc") { Clipboard.copy(item.body); app.show(Toast(text: String(localized: "Código copiado"))) }.buttonStyle(.plain).foregroundStyle(Ink.accent).font(.subheadline.weight(.medium)) }
            }
        }
        .onDisappear { app.library.commit(item) }
    }
}

struct HighlightsSection: View {
    let item: Item
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Trechos")
            ForEach(item.highlights) { h in
                Text(h.text).font(.system(.body, design: .serif)).lineSpacing(3).textSelection(.enabled)
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) { Capsule().fill(Ink.accentFill).frame(width: 3) }
                    .contextMenu {
                        Button("Copiar", systemImage: "doc.on.doc") { Clipboard.copy(h.text) }
                        Button("Apagar trecho", systemImage: "trash", role: .destructive) { item.highlights.removeAll { $0.id == h.id }; app.library.commit(item) }
                    }
            }
        }
    }
}

struct TagsSection: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Tags")
            FlowLayout {
                ForEach(item.tags, id: \.self) { t in
                    Button { app.router.show(.tag(t)) } label: { Chip(t) }
                        .buttonStyle(PressStyle())
                        .contextMenu { Button("Tirar tag", systemImage: "minus.circle", role: .destructive) { withAnimation(Motion.quick) { item.tags.removeAll { $0 == t } }; app.library.commit(item) } }
                        .accessibilityAction(named: Text("Tirar tag")) { item.tags.removeAll { $0 == t }; app.library.commit(item) }
                }
                HStack(spacing: 6) {
                    Image(systemName: "plus").imageScale(.small).foregroundStyle(Ink.quiet)
                    TextField("Nova tag", text: $draft).textFieldStyle(.plain).focused($focused).frame(width: 92).onSubmit(add).submitLabel(.done).autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                .font(.subheadline)
                .padding(.horizontal, 13)
                .frame(minHeight: 34)
                .overlay(Capsule().strokeBorder(.primary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .onTapGesture { focused = true }
            }
            let ideas = suggestions
            if focused, !ideas.isEmpty {
                FlowLayout { ForEach(ideas, id: \.self) { t in Button { draft = t; add() } label: { Chip(t, symbol: "plus") }.buttonStyle(PressStyle()) } }.transition(.opacity)
            }
        }
    }

    private var suggestions: [String] {
        let have = Set(item.tags), q = draft.folded
        return app.library.tagCounts().map(\.tag).filter { !have.contains($0) && (q.isEmpty || $0.folded.contains(q)) }.prefix(6).map(\.self)
    }

    private func add() {
        guard draft.nilIfBlank != nil else { return }
        withAnimation(Motion.quick) { item.add(tags: draft.split(separator: ",").map(String.init)) }
        app.library.commit(item)
        draft = ""
        Haptic.tick.play()
        focused = true
    }
}

struct ShelvesSection: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @Query(sort: \ItemCollection.sortIndex) private var collections: [ItemCollection]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Coleções")
            FlowLayout {
                ForEach(collections.filter { item.collectionIDs.contains($0.id) }) { c in
                    Button { app.router.show(.collection(c.id)) } label: { Chip(c.name, symbol: c.symbol) }.buttonStyle(PressStyle())
                        .contextMenu { Button("Tirar da coleção", systemImage: "minus.circle", role: .destructive) { app.library.remove([item], from: c) } }
                }
                Menu { CollectionPicker(items: [item]) } label: { Chip(String(localized: "Adicionar"), symbol: "plus") }.menuStyle(.button).buttonStyle(.plain)
            }
        }
    }
}

struct RemarkSection: View {
    @Bindable var item: Item
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Sua nota")
            TextField("Por que você guardou isto?", text: $item.remark, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...12).focused($focused)
                .padding(14)
                .background(Ink.veil, in: RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                .onChange(of: focused) { _, on in if !on { app.library.commit(item) } }
        }
    }
}

struct FactsSection: View {
    let item: Item
    @Environment(AppModel.self) private var app
    @State private var showsGraph = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("Informações").padding(.bottom, 8)
            HStack {
                Text("Tipo").foregroundStyle(Ink.quiet)
                Spacer()
                Picker("Tipo", selection: Binding { item.kind } set: { item.kind = $0; item.kindIsManual = true; app.library.commit(item); Haptic.tick.play() }) {
                    ForEach(ItemKind.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            .font(.subheadline)
            .frame(minHeight: 40)
            ForEach(rows, id: \.0) { r in Divider(); row(r.0, r.1) }
            if let url = item.url { Divider(); row(String(localized: "Link"), url.absoluteString.replacing(/^https?:\/\/(www\.)?/, with: ""), lines: 2) }
            let graph = (item.meta.openGraph ?? [:]).sorted { $0.key < $1.key }
            if !graph.isEmpty {
                Divider()
                DisclosureGroup(isExpanded: $showsGraph) {
                    VStack(spacing: 0) { ForEach(graph, id: \.key) { g in row(g.key, g.value); if g.key != graph.last?.key { Divider() } } }.padding(.top, 4)
                } label: { Text("Open Graph, \(graph.count) campos").font(.subheadline).foregroundStyle(.primary) }
                .tint(.secondary).padding(.vertical, 10)
            }
        }
    }

    private var rows: [(String, String)] {
        let m = item.meta
        var r: [(String, String)] = [(String(localized: "Guardado"), item.createdAt.formatted(date: .abbreviated, time: .shortened))]
        func add(_ k: String, _ v: String?) { if let v = v?.nilIfBlank { r.append((k, v)) } }
        add(String(localized: "Site"), item.siteName.nilIfBlank ?? item.host)
        add(String(localized: "Publicado"), m.publishedAt?.formatted(date: .long, time: .omitted))
        add(String(localized: "Direção"), m.director)
        add(String(localized: "Elenco"), m.cast?.prefix(5).joined(separator: ", "))
        add(String(localized: "Gêneros"), m.genres?.joined(separator: ", "))
        add(String(localized: "Editora"), m.publisher)
        add("ISBN", m.isbn)
        add(String(localized: "Plataforma"), m.platform)
        add(String(localized: "Offline"), item.hasOfflineCopy ? String(localized: "Texto salvo neste aparelho") : nil)
        return r
    }

    private func row(_ k: String, _ v: String, lines: Int = 4) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(k).foregroundStyle(Ink.quiet)
            Spacer(minLength: 0)
            Text(v).multilineTextAlignment(.trailing).lineLimit(lines).truncationMode(.middle).textSelection(.enabled)
        }
        .font(.subheadline)
        .padding(.vertical, 10)
    }
}
