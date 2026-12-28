import AcervoDesign
import AcervoKit
import PhotosUI
import SwiftUI

/// One field that takes anything. The object forms while the person types.
struct AddView: View {
    let initialText: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var shelf: UUID?
    @State private var isLater = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var stamped = false
    /// What the page says about itself, fetched while the sheet is open.
    @State private var found: (url: URL, card: CardModel)?
    @State private var previewID = UUID()
    @State private var path: [CatalogQuery] = []
    #if os(iOS)
    @State private var detent = PresentationDetent.medium
    #endif
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 22) {
                    preview.frame(height: isShort ? 112 : 190).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 0) {
                        TextField("Cole um link ou escreva uma nota", text: $text, axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(3...9).focused($focused).padding(16)
                            .accessibilityIdentifier("addField")
                        Divider()
                        HStack(spacing: 4) {
                            PasteButton(supportedContentTypes: [.url, .plainText, .image]) { providers in
                                Task { @MainActor in await paste(providers) }
                            }
                            .labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(Ink.accentFill)
                            Spacer()
                            PhotosPicker(selection: $photos, maxSelectionCount: 20, matching: .images) { Image(systemName: "photo").frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel(Text("Escolher fotos"))
                            Menu {
                                Picker("Coleção", selection: $shelf) {
                                    Text("Nenhuma").tag(UUID?.none)
                                    ForEach(app.library.collections().filter { !$0.isSmart }) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) }
                                }
                            } label: { Image(systemName: shelf == nil ? "square.stack" : "square.stack.fill").frame(width: 44, height: 44) }
                                .menuStyle(.button).buttonStyle(.plain).accessibilityLabel(Text("Coleção"))
                            Button { isLater.toggle(); Haptic.tick.play() } label: { Image(systemName: isLater ? "clock.fill" : "clock").frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel(Text("Para depois"))
                        }
                        .foregroundStyle(Ink.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    .background(Ink.panel, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                    catalogs
                }
                .padding(20)
                .animation(Motion.settle, value: isShort).animation(Motion.settle, value: draft == nil)
            }
            .background(Ink.desk)
            .navigationDestination(for: CatalogQuery.self) { q in CatalogView(query: q, shelf: shelf, isLater: isLater) { dismiss() } }
            .navigationTitle("Adicionar")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { save() }.disabled(text.nilIfBlank == nil || stamped).keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 540)
        #else
        .presentationDetents([.medium, .large], selection: $detent)
        .onChange(of: path) { _, new in if !new.isEmpty { detent = .large } }
        #endif
        .onAppear {
            text = initialText ?? ""
            if initialText == nil { focused = true }
            switch app.router.currentScope {
            case .later: isLater = true
            case .collection(let id): if app.library.collections().contains(where: { $0.id == id && !$0.isSmart }) { shelf = id }
            default: break
            }
        }
        .onChange(of: photos) { _, new in Task { await take(new) } }
        .task(id: draftURL) { await look() }
        .onDisappear { CoverStore.remove(previewID); CoverCache.shared.forget(previewID) }
    }

    // MARK: Catalogs

    /// Leaves room for the catalogs above the keyboard.
    private var isShort: Bool { draft == nil || wanted != nil }

    /// A name instead of a link: the catalogs may know it.
    private var wanted: String? {
        guard let t = text.nilIfBlank, draftURL == nil, t.count <= 60, !t.contains("\n") else { return nil }
        return t
    }

    @ViewBuilder private var catalogs: some View {
        if let wanted {
            Button { browse(nil, wanted) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.accent)
                    Text("Procurar “\(wanted)” nos catálogos").lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).frame(minHeight: 50)
                .background(Ink.panel, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .transition(.opacity)
        } else if draft == nil {
            VStack(alignment: .leading, spacing: 12) {
                Text("Ou procure nos catálogos").font(.subheadline).foregroundStyle(Ink.quiet).padding(.leading, 4)
                #if os(macOS)
                FlowLayout { chips }
                #else
                // One row, so it stays above the keyboard.
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { chips } }
                    .scrollClipDisabled()
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
        }
    }

    private var chips: some View {
        ForEach(Catalog.allCases) { c in Button { browse(c) } label: { Chip(c.title, symbol: c.symbol) }.buttonStyle(PressStyle()) }
    }

    private func browse(_ c: Catalog?, _ words: String = "") {
        focused = false
        if app.router.isCompact { path = [CatalogQuery(catalog: c, text: words)] } else { app.router.openCatalog(c, text: words) }
    }

    private var draftURL: URL? { text.nilIfBlank.flatMap { Capture.from(text: $0).url } }

    private func look() async {
        guard let url = draftURL else { found = nil; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let id = previewID
        let m = await MetadataService.shared.fetch(url, allowRendering: false)
        guard !Task.isCancelled, let title = m.title else { return }
        var card = CardModel(id: id, kind: m.kind ?? .link, title: title, subtitle: m.subtitle ?? "", site: m.siteName ?? "", host: URLNormalizer.displayHost(url), excerpt: m.excerpt ?? "", meta: m.meta)
        if let c = m.coverURL, let data = await MetadataService.shared.image(at: c), !Task.isCancelled, let s = CoverStore.save(data, for: id, maxPixel: 700) {
            CoverCache.shared.forget(id)
            card.hasCover = true
            card.aspect = s.aspect
        }
        guard !Task.isCancelled else { return }
        withAnimation(Motion.settle) { found = (url, card) }
    }

    private var draft: CardModel? {
        guard let clean = text.nilIfBlank else { return nil }
        let capture = Capture.from(text: clean)
        if let url = capture.url {
            if let found, found.url == url { return found.card }
            let g = MetadataService.shared.guess(url)
            return CardModel(id: previewID, kind: g.kind ?? .link, title: g.title ?? URLNormalizer.displayHost(url), host: URLNormalizer.displayHost(url), meta: g.meta)
        }
        return CardModel(id: previewID, kind: KindResolver.kind(forText: clean), title: clean.truncated(to: 80), body: clean)
    }

    @ViewBuilder private var preview: some View {
        if let draft {
            VStack(spacing: 10) {
                ObjectThumb(draft, side: isShort ? 80 : 150)
                    .id(draft.kind)
                    .overlay { if stamped { StampLanding(diameter: 92) { Haptic.stamp.play() } } }
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                VStack(spacing: 1) {
                    if found != nil, !draft.kind.printsOwnTitle { Text(draft.title).font(.subheadline.weight(.medium)).lineLimit(1) }
                    Text(draft.kind.title).font(.subheadline).foregroundStyle(Ink.quiet)
                }
                .contentTransition(.opacity)
            }
            .animation(Motion.lively, value: draft.kind)
        } else {
            HStack(spacing: -18) {
                ForEach(Array([ItemKind.book, .music, .video].enumerated()), id: \.offset) { i, k in
                    ObjectThumb(CardModel(kind: k, title: " "), side: 96).rotationEffect(.degrees(Double(i - 1) * 7)).offset(y: i == 1 ? -8 : 4)
                }
            }
            .compositingGroup().grayscale(1).opacity(0.3)
            .accessibilityHidden(true)
        }
    }

    private func save() {
        stamped = true
        focused = false
        Task {
            try? await Task.sleep(for: .milliseconds(620))
            var c = Capture.from(text: text)
            if URLNormalizer.allURLs(in: text).count > 1, c.url == nil || text.split(whereSeparator: \.isWhitespace).count > 1, app.save(text: text) > 1 { dismiss(); return }
            c.collectionID = shelf
            c.isLater = isLater
            app.library.save(c)
            if let a = app.library.lastArrival { app.show(Toast(text: a.wasDuplicate ? String(localized: "Você já tinha guardado isto") : String(localized: "Guardado em \(a.kind.pluralTitle)"), itemID: a.id, isArrival: true)) }
            dismiss()
        }
    }

    private func paste(_ providers: [NSItemProvider]) async {
        for p in providers {
            if p.canLoadObject(ofClass: URL.self), let u = await object(p, URL.self) { text = u.absoluteString }
            else if p.canLoadObject(ofClass: String.self), let s = await object(p, String.self) { text = s }
            else { await DropReader.save(p, into: app); dismiss() }
        }
    }

    private func object<T: _ObjectiveCBridgeable & Sendable>(_ p: NSItemProvider, _: T.Type) async -> T? where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { c in _ = p.loadObject(ofClass: T.self) { v, _ in c.resume(returning: v) } }
    }

    private func take(_ picks: [PhotosPickerItem]) async {
        var last: Item?
        for p in picks { if let d = try? await p.loadTransferable(type: Data.self) { last = app.library.save(Capture(collectionID: shelf, isLater: isLater), image: d) } }
        if last != nil { app.show(Toast(text: picks.count == 1 ? String(localized: "Guardado em Imagens") : String(localized: "\(picks.count) itens guardados"), itemID: last?.id, isArrival: true)); dismiss() }
    }
}
