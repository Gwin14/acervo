import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

/// Decides between reading and watching for a saved item.
struct ItemReader: View {
    @Query private var found: [Item]
    @Environment(AppModel.self) private var app
    init(id: UUID) { _found = Query(filter: #Predicate<Item> { $0.id == id }) }

    var body: some View {
        if let item = found.first {
            if let video = item.meta.embed.flatMap(Embed.init) {
                WatchView(embed: video, title: item.displayTitle, author: item.subtitle, text: item.excerpt, url: item.url, start: item.progress, duration: item.meta.durationSeconds, itemID: item.id) { app.library.setProgress($0, on: item) }
            } else {
                ArticleLoader(source: .item(item))
            }
        }
    }
}

struct EntryReader: View {
    @Query private var found: [FeedEntry]
    @Environment(AppModel.self) private var app
    init(key: String) { _found = Query(filter: #Predicate<FeedEntry> { $0.key == key }) }

    var body: some View {
        if let e = found.first {
            Group {
                if let v = e.videoID {
                    WatchView(embed: .youtube(v), title: e.title, author: e.author, text: e.excerpt, url: e.url, start: e.progress, duration: nil, entry: e) { e.progress = $0 }
                } else {
                    ArticleLoader(source: .entry(e))
                }
            }
            .onAppear { if !e.isRead { e.isRead = true; try? app.library.context.save() } }
        }
    }
}

enum ArticleSource {
    case item(Item), entry(FeedEntry)
    var url: URL? { switch self { case .item(let i): i.url; case .entry(let e): e.url } }
    var title: String { switch self { case .item(let i): i.displayTitle; case .entry(let e): e.title } }
    var progress: Double { switch self { case .item(let i): i.progress; case .entry(let e): e.progress } }
}

struct ArticleLoader: View {
    let source: ArticleSource
    @Environment(AppModel.self) private var app
    @State private var document: ReaderDocument?
    @State private var failed = false

    var body: some View {
        Group {
            if let document { ReaderView(document: document, source: source) } else if failed {
                EmptyShelf(kind: .article, title: String(localized: "Não deu para montar a leitura"), message: app.network.isOnline ? String(localized: "Esta página não separa o texto do resto. Ela abre bem no navegador.") : String(localized: "Você está sem conexão e esta página ainda não tinha sido salva.")) {
                    if let url = source.url { Button("Abrir página original") { app.openLink(url) }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large) }
                    Button("Tentar de novo") { failed = false; Task { await load() } }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    Text(source.title).font(.system(.largeTitle, design: .serif, weight: .bold))
                    SkeletonLines(5); SkeletonLines(6); SkeletonLines(4)
                    Spacer()
                }
                .padding(24).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
        }
        .background(Ink.desk.ignoresSafeArea())
        .task { await load() }
        .hidesTabBar()
    }

    private func load() async {
        guard document == nil else { return }
        switch source {
        case .item(let i):
            if let saved = await Self.read(i.id) { document = saved; return }
            guard let url = i.url else { failed = true; return }
            let found = await MetadataService.shared.fetch(url)
            if let doc = found.article {
                ArticleStore.save(doc, for: i.id)
                i.hasOfflineCopy = true
                document = doc
            } else { failed = true }
        case .entry(let e):
            // Feeds that carry the whole text open instantly and offline.
            var inline = e.contentHTML.flatMap { ReaderExtractor.document(from: HTMLParser.parse($0), url: e.url ?? URL(string: "https://invalid.local")!, title: e.title) }
            inline?.byline = e.author.nilIfBlank
            inline?.publishedAt = e.publishedAt
            if let inline, inline.wordCount > 220 { document = inline; return }
            if let url = e.url, let doc = await MetadataService.shared.fetch(url).article, doc.wordCount > (inline?.wordCount ?? 0) { document = doc } else if let inline, !inline.blocks.isEmpty { document = inline } else { failed = true }
        }
    }

    @concurrent private static func read(_ id: UUID) async -> ReaderDocument? { ArticleStore.load(id) }
}

extension View {
    @ViewBuilder func hidesTabBar(_ hides: Bool = true) -> some View {
        #if os(iOS)
        toolbarVisibility(hides ? .hidden : .automatic, for: .tabBar)
        #else
        self
        #endif
    }
}

struct PaperColors {
    var ground: Color, text: Color, soft: Color, mark: Color
    var scheme: ColorScheme?

    init(_ p: ReaderPaper) {
        switch p {
        case .automatic: self.init(Color(light: "#FBFBFA", dark: "#151717"), Color(light: "#1B1D1D", dark: "#D9DCDB"), Color(light: "#666B6B", dark: "#959B9A"), Color(light: "#CFE6D9", dark: "#23483A"), nil)
        case .sepia: self.init(Color(light: "#F5EDDC", dark: "#F5EDDC"), Color(light: "#3A2F22", dark: "#3A2F22"), Color(light: "#7D6C55", dark: "#7D6C55"), Color(light: "#E3D3AC", dark: "#E3D3AC"), .light)
        case .grey: self.init(Color(light: "#4A4D4F", dark: "#4A4D4F"), Color(light: "#E6E8E8", dark: "#E6E8E8"), Color(light: "#B4B9B9", dark: "#B4B9B9"), Color(light: "#3D6A56", dark: "#3D6A56"), .dark)
        case .night: self.init(Color(light: "#000000", dark: "#000000"), Color(light: "#BFC3C2", dark: "#BFC3C2"), Color(light: "#818786", dark: "#818786"), Color(light: "#1D3F31", dark: "#1D3F31"), .dark)
        }
    }

    private init(_ g: Color, _ t: Color, _ s: Color, _ m: Color, _ c: ColorScheme?) { ground = g; text = t; soft = s; mark = m; scheme = c }
}

/// Moves on every frame of a scroll. Kept apart from the page so that only the reading line is drawn again, and not the text.
@Observable private final class ReadingPlace {
    var progress = 0.0
    /// Counting the words of a long article takes longer than a frame, so it happens once.
    @ObservationIgnored private var minutes: Int?

    func minutes(of document: ReaderDocument) -> Int {
        if let minutes { return minutes }
        let count = document.readingMinutes
        minutes = count
        return count
    }
}

struct ReaderView: View {
    let document: ReaderDocument
    let source: ArticleSource
    @Environment(AppModel.self) private var app
    @State private var place = ReadingPlace()
    @State private var showsType = false
    @Environment(\.isCovered) private var isCovered
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var position = ScrollPosition(idType: Int.self)
    @State private var restored = false

    var body: some View {
        let prefs = app.preferences, paper = PaperColors(prefs.readerPaper), speaker = app.speaker, marks = marks
        ScrollView {
            LazyVStack(alignment: .leading, spacing: prefs.readingSize(typeSize) * 1.05) {
                header(paper)
                ForEach(document.blocks.indices, id: \.self) { i in
                    BlockView(block: document.blocks[i], isMarked: marks.contains(i), isSpoken: speaker.block == i, paper: paper)
                        .contextMenu { blockMenu(i) }
                        .id(i)
                }
                footer(paper)
            }
            .scrollTargetLayout()
            .padding(.horizontal, 22)
            .padding(.vertical, 26)
            .frame(maxWidth: prefs.readerWidth)
            .frame(maxWidth: .infinity)
        }
        .fadesUnderToolbar()
        .scrollPosition($position, anchor: .top)
        .onScrollGeometryChange(for: Double.self) { @Sendable g in
            let travel = g.contentSize.height - g.containerSize.height
            return travel > 40 ? min(1, max(0, (g.contentOffset.y + g.contentInsets.top) / travel)) : 1
        } action: { _, v in place.progress = v }
        // Writing to the library takes time, so it waits for the page to rest.
        .onScrollPhaseChange { _, phase in if phase == .idle, restored { save(place.progress) } }
        .background(paper.ground.ignoresSafeArea())
        .foregroundStyle(paper.text)
        .preferredColorScheme(paper.scheme ?? app.preferences.appearance.scheme)
        .toolbar { if !isCovered { toolbar } }
        .inlineTitle()
        .pageTitle("")
        .overlay(alignment: .bottom) { ReadingLine(place: place).ignoresSafeArea() }
        .safeAreaInset(edge: .bottom) { if speaker.isSpeaking { SpeechBar(document: document).transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(Motion.settle, value: speaker.isSpeaking)
        .onChange(of: speaker.block) { _, b in if let b { withAnimation(Motion.settle) { position.scrollTo(id: b, anchor: .center) } } }
        .task {
            // Comes back to the paragraph where the person stopped.
            let p = source.progress
            if p > 0.03, p < 0.97 {
                try? await Task.sleep(for: .milliseconds(120))
                position.scrollTo(id: Int(p * Double(document.blocks.count)), anchor: .top)
            }
            try? await Task.sleep(for: .milliseconds(500))
            restored = true
        }
        .onDisappear { app.speaker.stop(); if restored { save(place.progress) } }
    }

    private var marks: Set<Int> { if case .item(let i) = source { Set(i.highlights.map(\.blockIndex)) } else { [] } }

    private func save(_ v: Double) {
        switch source {
        case .item(let i): app.library.setProgress(max(v, 0.01), on: i)
        case .entry(let e): e.progress = v
        }
    }

    private func header(_ paper: PaperColors) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: app.preferences.readingSize(typeSize) * 1.75, weight: .bold, design: app.preferences.readerFace.design))
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            Text(byline).font(.subheadline).foregroundStyle(paper.soft)
        }
        .padding(.bottom, 6)
    }

    /// The name the person gave wins over the one in the page.
    private var title: String {
        if case .item(let i) = source, let given = i.title.nilIfBlank { return given }
        return document.title.nilIfBlank ?? source.title
    }

    private var byline: String {
        [document.byline, document.siteName ?? source.url.map(URLNormalizer.displayHost), document.publishedAt?.formatted(date: .abbreviated, time: .omitted), String(localized: "\(place.minutes(of: document)) min de leitura")]
            .compactMap { $0?.nilIfBlank }.joined(separator: "  ·  ")
    }

    private func footer(_ paper: PaperColors) -> some View {
        VStack(spacing: 16) {
            Rectangle().fill(paper.soft.opacity(0.3)).frame(width: 60, height: 1)
            if case .entry(let e) = source { SaveEntryButton(entry: e).buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large) }
            if let url = source.url { Button("Visitar o site original") { app.openLink(url) }.buttonStyle(.plain).foregroundStyle(paper.soft).font(.subheadline.weight(.medium)) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    @ViewBuilder private func blockMenu(_ i: Int) -> some View {
        let text = document.blocks[i].plainText
        if case .item(let item) = source, let text {
            if marks.contains(i) {
                Button("Tirar destaque", systemImage: "highlighter") { item.highlights.removeAll { $0.blockIndex == i }; app.library.commit(item) }
            } else {
                Button("Destacar trecho", systemImage: "highlighter") { item.highlights.append(Highlight(text: text, blockIndex: i)); app.library.commit(item); Haptic.success.play() }
            }
        }
        if let text {
            Button("Copiar", systemImage: "doc.on.doc") { Clipboard.copy(text) }
            Button("Ouvir daqui", systemImage: "speaker.wave.2") { app.speaker.start(document, from: i) }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if case .entry(let e) = source { SaveEntryButton(entry: e, iconOnly: true) }
            Button("Ouvir", systemImage: "headphones") { app.speaker.isSpeaking ? app.speaker.stop() : app.speaker.start(document) }
            Button("Texto", systemImage: "textformat.size") { showsType = true }
                .popover(isPresented: $showsType) { TypePanel().presentationCompactAdaptation(.popover).preferredColorScheme(PaperColors(app.preferences.readerPaper).scheme ?? app.preferences.appearance.scheme) }
            Menu("Mais", systemImage: "ellipsis") {
                if let url = source.url {
                    Button("Visitar o site original", systemImage: "safari") { app.openLink(url) }
                    ShareLink(item: url)
                }
                if case .item(let i) = source { Button("Perguntar", systemImage: "text.bubble") { app.router.sheet = .ask(i.id) } }
                Button("Copiar texto", systemImage: "doc.on.doc") { Clipboard.copy(document.plainText); app.show(Toast(text: String(localized: "Texto copiado"))) }
            }
        }
    }
}

private struct ReadingLine: View {
    let place: ReadingPlace
    var body: some View {
        GeometryReader { g in Rectangle().fill(Ink.accent).frame(width: g.size.width * place.progress) }.frame(height: 3).accessibilityHidden(true)
    }
}

struct SaveEntryButton: View {
    let entry: FeedEntry
    var iconOnly = false
    @Environment(AppModel.self) private var app
    var body: some View {
        let saved = entry.savedItemID != nil
        Button {
            guard !saved else { if let id = entry.savedItemID { app.router.push(.item(id)) }; return }
            if app.library.save(entry) != nil { Haptic.stamp.play(); app.show(Toast(text: String(localized: "Guardado na biblioteca"), itemID: entry.savedItemID, isArrival: true)) }
        } label: {
            Label(saved ? "Guardado" : "Guardar", systemImage: saved ? "checkmark.circle.fill" : "plus.square.on.square").contentTransition(.symbolEffect(.replace))
        }
    }
}

struct SpeechBar: View {
    let document: ReaderDocument
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 18) {
            Button { app.speaker.toggle() } label: { Image(systemName: app.speaker.isPaused ? "play.fill" : "pause.fill").font(.title3).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44) }.accessibilityLabel(Text(app.speaker.isPaused ? "Continuar" : "Pausar"))
            Text(app.speaker.isPaused ? "Leitura pausada" : "Lendo em voz alta").font(.subheadline.weight(.medium))
            Button { app.speaker.stop() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel(Text("Parar"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 8)
    }
}

struct TypePanel: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var p = app.preferences
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 0) {
                Button { p.readerSize = max(14, p.readerSize - 1); Haptic.tick.play() } label: { Image(systemName: "textformat.size.smaller").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.accessibilityLabel(Text("Texto menor"))
                Divider().frame(height: 24)
                Button { p.readerSize = min(34, p.readerSize + 1); Haptic.tick.play() } label: { Image(systemName: "textformat.size.larger").frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.accessibilityLabel(Text("Texto maior"))
            }
            .buttonStyle(.plain)
            .background(.primary.opacity(0.06), in: Capsule())
            Picker("Fonte", selection: $p.readerFace) { ForEach(ReaderFace.allCases) { Text($0.title).tag($0) } }
            HStack(spacing: 12) {
                ForEach(ReaderPaper.allCases) { paper in
                    let c = PaperColors(paper)
                    Button { p.readerPaper = paper; Haptic.tick.play() } label: {
                        Text(verbatim: "Aa").font(.system(.body, design: .serif, weight: .semibold)).foregroundStyle(c.text).frame(maxWidth: .infinity, minHeight: 48)
                            .background(c.ground, in: RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).strokeBorder(p.readerPaper == paper ? Ink.accent : Ink.hairline, lineWidth: p.readerPaper == paper ? 2.5 : 1))
                    }
                    .buttonStyle(.plain).accessibilityLabel(Text(paper.title))
                }
            }
            if !app.router.isCompact { LabeledContent("Largura") { Slider(value: $p.readerWidth, in: 520...960, step: 20).frame(width: 160) } }
        }
        .padding(20)
        .frame(width: 310)
    }
}

/// Native drawing for each kind of block.
struct BlockView: View {
    let block: ReaderBlock
    let isMarked: Bool
    let isSpoken: Bool
    let paper: PaperColors
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let size = app.preferences.readingSize(typeSize), face = app.preferences.readerFace.design
        content(size, face)
            .background { if isMarked || isSpoken { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(paper.mark.opacity(isSpoken && !isMarked ? 0.6 : 1)).padding(-7).transition(.opacity) } }
            .animation(Motion.quick, value: isMarked)
            .animation(Motion.quick, value: isSpoken)
    }

    @ViewBuilder private func content(_ size: Double, _ face: Font.Design) -> some View {
        switch block {
        case .heading(let level, let runs):
            text(runs).font(.system(size: size * (level <= 2 ? 1.36 : 1.14), weight: .bold, design: face)).padding(.top, size * 0.6).accessibilityAddTraits(.isHeader)
        case .paragraph(let runs):
            text(runs).font(.system(size: size, design: face)).lineSpacing(size * 0.42).textSelection(.enabled)
        case .quote(let runs):
            text(runs).font(.system(size: size, design: face)).italic().lineSpacing(size * 0.4).foregroundStyle(paper.soft).textSelection(.enabled)
                .padding(.leading, 18).overlay(alignment: .leading) { Capsule().fill(paper.soft.opacity(0.45)).frame(width: 3) }
        case .list(let entries):
            VStack(alignment: .leading, spacing: size * 0.5) {
                ForEach(entries.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: entries[i].ordinal.map { "\($0)." } ?? "•").foregroundStyle(paper.soft).monospacedDigit().frame(minWidth: 20, alignment: .trailing)
                        text(entries[i].runs).lineSpacing(size * 0.36).textSelection(.enabled)
                    }
                    .padding(.leading, CGFloat(entries[i].level) * 20)
                }
            }
            .font(.system(size: size, design: face))
        case .code(let code, _):
            ScrollView(.horizontal, showsIndicators: false) { Text(code).font(.system(size: size * 0.78, design: .monospaced)).lineSpacing(4).textSelection(.enabled).padding(16) }
                .background(paper.text.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
        case .image(let url, let caption, let aspect):
            ReaderImage(url: url, caption: caption, aspect: aspect, soft: paper.soft)
        case .table(let rows):
            if rows.allSatisfy({ $0.count == 2 }) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows.indices, id: \.self) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(rows[r][0]).foregroundStyle(paper.soft).frame(width: size * 6.6, alignment: .leading)
                            Text(rows[r][1]).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }
                        if r < rows.count - 1 { Rectangle().fill(paper.soft.opacity(0.25)).frame(height: 1) }
                    }
                }
                .font(.system(size: size * 0.8))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 10) {
                        ForEach(rows.indices, id: \.self) { r in
                            GridRow { ForEach(rows[r].indices, id: \.self) { c in Text(rows[r][c]).fontWeight(r == 0 ? .semibold : .regular).frame(minWidth: rows[r][c].count > 24 ? 200 : nil, maxWidth: 240, alignment: .leading).fixedSize(horizontal: false, vertical: true) } }
                            if r < rows.count - 1 { Rectangle().fill(paper.soft.opacity(0.25)).frame(height: 1) }
                        }
                    }
                    .font(.system(size: size * 0.8))
                }
            }
        case .embed(let url):
            if let id = YouTube.videoID(in: url) {
                InlineVideo(videoID: id, url: url)
            } else {
                Button { app.openLink(url) } label: { Label(URLNormalizer.displayHost(url), systemImage: "play.rectangle").padding(16).frame(maxWidth: .infinity, alignment: .leading).background(paper.text.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.well, style: .continuous)) }.buttonStyle(PressStyle())
            }
        case .divider:
            Rectangle().fill(paper.soft.opacity(0.3)).frame(height: 1).padding(.vertical, 8)
        }
    }

    private func text(_ runs: [InlineRun]) -> Text {
        var out = AttributedString()
        for r in runs {
            var a = AttributedString(r.text)
            var intent: InlinePresentationIntent = []
            if r.bold { intent.insert(.stronglyEmphasized) }
            if r.italic { intent.insert(.emphasized) }
            if r.code { intent.insert(.code) }
            if r.strike { intent.insert(.strikethrough) }
            if !intent.isEmpty { a.inlinePresentationIntent = intent }
            if r.baseline != 0 { a.baselineOffset = r.baseline > 0 ? 6 : -4; a.font = .system(size: app.preferences.readingSize(typeSize) * 0.7) }
            if let l = r.link { a.link = l; a.foregroundColor = paper.text; a.underlineStyle = .init(pattern: .solid, color: Ink.accent.opacity(0.75)) }
            out += a
        }
        return Text(out)
    }
}

struct ReaderImage: View {
    let url: URL
    let caption: String?
    let aspect: Double?
    let soft: Color
    private static let pixels = 1600
    @State private var loaded: CGImage?
    @State private var failed = false

    var body: some View {
        // Back on screen, the picture takes its place at once and the text does not jump.
        let image = loaded ?? RemoteImages.shared.cached(url, Self.pixels)
        if !failed {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit).transition(.opacity) } else {
                        Rectangle().fill(soft.opacity(0.14)).aspectRatio(aspect ?? 1.6, contentMode: .fit)
                    }
                }
                .frame(maxWidth: image.map { CGFloat($0.width) } ?? .infinity, maxHeight: 760)
                .continuousCorners(Radius.well)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let caption = caption?.nilIfBlank { Text(caption).font(.footnote).foregroundStyle(soft) }
            }
            .task {
                if let hit = RemoteImages.shared.cached(url, Self.pixels) { loaded = hit; return }
                let found = await RemoteImages.shared.image(url, maxPixel: Self.pixels)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.quick) { loaded = found; failed = found == nil }
            }
        }
    }
}
