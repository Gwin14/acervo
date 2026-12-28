import AcervoDesign
import AcervoKit
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
typealias PlatformController = UIViewController
#else
import AppKit
typealias PlatformController = NSViewController
#endif

/// Saves the moment it opens. Everything after that is optional.
@objc(ShareViewController)
final class ShareViewController: PlatformController {
    private let model = ShareModel()

    #if os(iOS)
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let host = UIHostingController(rootView: SharePanel(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        begin()
    }

    /// Swiping the sheet away keeps what was chosen in it.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.commit()
    }
    #else
    override func loadView() {
        view = NSHostingView(rootView: SharePanel(model: model).frame(width: 340, height: 400))
        begin()
    }
    #endif

    private func begin() {
        model.complete = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.take(items) }
    }
}

@Observable
final class ShareModel {
    enum Phase { case reading, saved, failed }
    var phase = Phase.reading
    var cards: [CardModel] = []
    var shelves = LibrarySnapshot.load().shelves
    var shelf: UUID?
    var isLater = false
    var remark = ""
    /// How long the panel stays when nobody touches it: enough to read it and pick a collection.
    private static let patience = Duration.seconds(6)
    /// Once the person touches something the panel waits for them.
    var isHeld = false
    /// The content fades first, because the system takes the sheet down empty.
    var isLeaving = false
    @ObservationIgnored var complete: () -> Void = {}
    func close() { isLeaving = true }
    @ObservationIgnored private var isCommitted = false
    @ObservationIgnored private var captures: [(Capture, Data?)] = []

    func take(_ items: [NSExtensionItem]) async {
        var found: [(Capture, Data?)] = []
        for item in items {
            let note = item.attributedContentText?.string
            for p in item.attachments ?? [] { if let c = await read(p, note: note) { found.append(c) } }
            if found.isEmpty, let note = note?.nilIfBlank { found.append((Capture.from(text: note), nil)) }
        }
        // Safari sends the page and the bare link. The richer one wins.
        let rich = found.filter { $0.0.html != nil }
        if !rich.isEmpty { found = rich }
        let links = found.filter { $0.0.url != nil }
        if !links.isEmpty { found = links }
        guard !found.isEmpty else { phase = .failed; return }
        captures = found
        cards = found.prefix(3).map { card(for: $0.0) }
        do { for (c, d) in found { try Inbox.put(c, image: d) } } catch { phase = .failed; return }
        phase = .saved
        try? await Task.sleep(for: Self.patience)
        if !isHeld { close() }
    }

    func finish() {
        commit()
        close()
    }

    /// Writes the choices made after the item was already saved.
    func commit() {
        guard !isCommitted else { return }
        isCommitted = true
        if shelf != nil || isLater || remark.nilIfBlank != nil {
            for (c, d) in captures {
                var c = c
                c.collectionID = shelf
                c.isLater = isLater
                c.remark = remark.nilIfBlank ?? c.remark
                try? Inbox.put(c, image: d)
            }
        }
    }

    private func card(for c: Capture) -> CardModel {
        if let url = c.url {
            let g = MetadataService.shared.guess(url)
            let page = c.html.map { PageMetadataExtractor.extract(from: HTMLParser.parse($0), url: url) }
            let kind = g.kind ?? page?.kind ?? .link
            return CardModel(id: c.id, kind: kind, title: MetadataService.tidy(c.title?.nilIfBlank ?? page?.title ?? g.title ?? URLNormalizer.displayHost(url), site: page?.siteName, url: url), subtitle: page?.subtitle ?? "", host: URLNormalizer.displayHost(url), meta: g.meta)
        }
        if c.imageFile != nil || c.text == nil { return CardModel(id: c.id, kind: .image, title: c.title ?? "") }
        return CardModel(id: c.id, kind: KindResolver.kind(forText: c.text ?? ""), title: "", body: c.text ?? "")
    }

    private func read(_ p: NSItemProvider, note: String?) async -> (Capture, Data?)? {
        if p.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier), let page = await page(p) { return (page, nil) }
        if p.hasItemConformingToTypeIdentifier(UTType.image.identifier), let d = await data(p, .image) { return (Capture(title: p.suggestedName), d) }
        if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let u = await url(p), !u.isFileURL {
            return (Capture(url: u, title: note?.nilIfBlank.flatMap { URLNormalizer.firstURL(in: $0) == nil && $0.count < 200 ? $0 : nil }), nil)
        }
        if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let s = await text(p) { return (Capture.from(text: s), nil) }
        return nil
    }

    private func page(_ p: NSItemProvider) async -> Capture? {
        await withCheckedContinuation { done in
            p.loadItem(forTypeIdentifier: UTType.propertyList.identifier) { value, _ in
                let r = (value as? NSDictionary)?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: String]
                guard let r, let url = r["url"].flatMap(URL.init(string:)) else { done.resume(returning: nil); return }
                done.resume(returning: Capture(url: url, title: r["title"]?.nilIfBlank, html: r["html"]?.nilIfBlank, selection: r["selection"]?.nilIfBlank))
            }
        }
    }

    private func url(_ p: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in _ = p.loadObject(ofClass: URL.self) { u, _ in done.resume(returning: u) } }
    }

    private func text(_ p: NSItemProvider) async -> String? {
        await withCheckedContinuation { done in _ = p.loadObject(ofClass: String.self) { s, _ in done.resume(returning: s) } }
    }

    private func data(_ p: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { done in _ = p.loadDataRepresentation(for: type) { d, _ in done.resume(returning: d) } }
    }
}

struct SharePanel: View {
    @Bindable var model: ShareModel
    @FocusState private var writes: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            object.frame(minHeight: 120, maxHeight: 270)
            VStack(spacing: 4) {
                Text(title).font(.title2.bold()).multilineTextAlignment(.center).contentTransition(.identity)
                if let t = model.cards.first?.title.nilIfBlank, model.phase == .saved { Text(t).font(.body).foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineLimit(2) }
            }
            .padding(.top, 28)
            .transaction { $0.animation = nil }
            Spacer(minLength: 20)
            controls
        }
        .padding(20)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if writes { writes = false } else if model.phase != .reading { model.finish() } }
        .opacity(model.isLeaving ? 0 : 1)
        .tint(Ink.accent)
        .animation(Motion.settle, value: model.phase)
        .onChange(of: model.isLeaving) {
            withAnimation(.easeOut(duration: 0.14)) {} completion: { model.complete() }
        }
        .animation(.easeOut(duration: 0.14), value: model.isLeaving)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: model.phase) { _, new in new == .saved }
    }

    @ViewBuilder private var controls: some View {
        if model.phase == .saved {
            VStack(spacing: 16) {
                if !model.shelves.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.shelves) { s in
                                Button { model.isHeld = true; model.shelf = model.shelf == s.id ? nil : s.id } label: { Chip(s.name, symbol: s.symbol, isOn: model.shelf == s.id) }.buttonStyle(PressStyle())
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.horizontal, -20)
                    .onScrollPhaseChange { _, new in if new == .interacting { model.isHeld = true } }
                }
                HStack(spacing: 10) {
                    TextField("Adicionar uma nota", text: $model.remark).textFieldStyle(.plain).focused($writes).submitLabel(.done).padding(.horizontal, 16).frame(minHeight: 44).background(.primary.opacity(0.06), in: Capsule())
                        .onChange(of: writes) { _, on in if on { model.isHeld = true } }
                    Button { model.isHeld = true; model.isLater.toggle() } label: { Image(systemName: model.isLater ? "clock.fill" : "clock").frame(width: 44, height: 44).background(.primary.opacity(0.06), in: Circle()).contentTransition(.symbolEffect(.replace)) }
                        .buttonStyle(.plain).foregroundStyle(Ink.accent).accessibilityLabel(Text("Para depois"))
                }
                Button { model.finish() } label: { Text("Concluir").font(.headline).frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
            }
            .transition(.opacity)
        } else if model.phase == .failed {
            Button("Fechar") { model.close() }.buttonStyle(.glass).controlSize(.large)
        }
    }

    private var title: LocalizedStringKey {
        switch model.phase {
        case .reading: "Lendo a página"
        case .saved: model.cards.count > 1 ? "Itens guardados" : "Guardado em \(model.cards.first?.kind.pluralTitle ?? "")"
        case .failed: "Não encontramos nada para guardar aqui"
        }
    }

    @ViewBuilder private var object: some View {
        if model.cards.isEmpty { SkeletonLines(3).frame(width: 150) } else {
            ZStack {
                ForEach(Array(model.cards.enumerated()).reversed(), id: \.element.id) { i, c in
                    let ratio = ObjectMetrics.ratio(c), w = min(230, 250 / max(0.6, ratio))
                    ObjectView(c, width: w).rotationEffect(.degrees(Double(i) * 7)).offset(x: CGFloat(i) * 24)
                }
                if model.phase == .saved { StampLanding(diameter: 92).offset(x: 104, y: 74) }
            }
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
    }
}
