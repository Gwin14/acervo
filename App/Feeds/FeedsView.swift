import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

enum FeedFilter: String, CaseIterable, Identifiable {
    case all, read, watch, listen
    var id: String { rawValue }
    var title: LocalizedStringKey { switch self { case .all: "Tudo"; case .read: "Ler"; case .watch: "Assistir"; case .listen: "Ouvir" } }
    func accepts(_ e: FeedEntry) -> Bool {
        switch self { case .all: true; case .read: e.videoID == nil && e.audioURLString == nil; case .watch: e.videoID != nil; case .listen: e.audioURLString != nil }
    }
}

struct FeedsView: View {
    var feedID: UUID?
    @Environment(AppModel.self) private var app
    @Query(sort: \Feed.title) private var feeds: [Feed]
    @Query private var entries: [FeedEntry]
    @State private var filter = FeedFilter.all
    @AppStorage("feeds.onlyUnread") private var onlyUnread = false
    @State private var refreshing = false
    @Environment(\.isCovered) private var isCovered

    init(feedID: UUID? = nil) {
        self.feedID = feedID
        var d = feedID.map { id in FetchDescriptor<FeedEntry>(predicate: #Predicate { $0.feedID == id }, sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]) } ?? FetchDescriptor<FeedEntry>(sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        d.fetchLimit = 400
        _entries = Query(d, animation: Motion.settle)
    }

    var body: some View {
        let names = Dictionary(feeds.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = entries.filter { filter.accepts($0) && (!onlyUnread || !$0.isRead) }
        let current = feeds.first { $0.id == feedID }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if feeds.isEmpty {
                    EmptyShelf(kind: .podcast, title: String(localized: "Siga o que você gosta"), message: String(localized: "Blogs, canais do YouTube, podcasts e newsletters chegam aqui, prontos para ler e assistir sem sair do app.")) {
                        Button("Seguir um feed") { app.router.sheet = .addFeed }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
                    }
                    .padding(.top, 60)
                } else {
                    if feedID == nil, app.router.isCompact { SourceStrip(feeds: feeds) }
                    if hasMixedKinds { Picker("Mostrar", selection: $filter) { ForEach(FeedFilter.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().padding(.vertical, 12) }
                    if let error = current?.lastError { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Ink.quiet).padding(.vertical, 10) }
                    if shown.isEmpty {
                        EmptyShelf(title: onlyUnread ? String(localized: "Tudo lido") : String(localized: "Nada chegou ainda"), message: onlyUnread ? String(localized: "Quando algo novo sair, aparece aqui.") : String(localized: "Puxe para atualizar.")).padding(.top, 40)
                    }
                    ForEach(shown) { e in
                        EntryRow(entry: e, feed: names[e.feedID], showsFeed: feedID == nil)
                        Divider()
                    }
                }
            }
            .padding(.horizontal, app.router.isCompact ? 16 : 28)
            .padding(.bottom, 40)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
        }
        .fadesUnderToolbar()
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle(current?.title ?? String(localized: "Feeds"))
        .largeTitle()
        .refreshable { await refresh(current) }
        .toolbar { if !isCovered {
            ToolbarItem(placement: .primaryAction) { Button("Seguir um feed", systemImage: "plus") { app.router.sheet = .addFeed } }
            ToolbarItem(placement: .primaryAction) {
                Menu("Mais", systemImage: "ellipsis") {
                    Toggle("Só não lidos", systemImage: "circle.inset.filled", isOn: $onlyUnread)
                    Button("Marcar tudo como lido", systemImage: "checkmark") { for e in shown { e.isRead = true }; try? app.library.context.save(); Haptic.success.play() }
                    Button("Atualizar", systemImage: "arrow.clockwise") { Task { await refresh(current) } }.keyboardShortcut("r").disabled(refreshing)
                    if let current { Divider(); FeedMenu(feed: current) }
                }
            }
        } }
    }

    private var hasMixedKinds: Bool { Set(entries.prefix(200).map { $0.videoID != nil ? 1 : $0.audioURLString != nil ? 2 : 0 }).count > 1 }

    private func refresh(_ only: Feed?) async {
        refreshing = true
        await app.library.refresh(only.map { [$0] })
        refreshing = false
    }
}

struct SourceStrip: View {
    let feeds: [Feed]
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .caption) private var labelWidth = 78
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(feeds) { f in
                    Button { app.router.push(.feed(f.id)) } label: {
                        VStack(spacing: 6) {
                            SiteIcon(url: f.iconURL, name: f.title, size: 54)
                            Text(f.title).font(.caption).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).frame(width: labelWidth).foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu { FeedMenu(feed: f) }
                }
            }
            .padding(.vertical, 8)
        }
        .scrollClipDisabled()
    }
}

struct FeedMenu: View {
    let feed: Feed
    @Environment(AppModel.self) private var app
    var body: some View {
        if let s = feed.siteURL { Button("Visitar o site", systemImage: "safari") { app.openLink(s) } }
        Button("Copiar endereço do feed", systemImage: "doc.on.doc") { Clipboard.copy(feed.urlString) }
        Button("Deixar de seguir", systemImage: "minus.circle", role: .destructive) {
            app.router.pop()
            if app.router.place == .feed(feed.id) { app.router.place = .feeds }
            app.library.unfollow(feed)
        }
    }
}

struct EntryRow: View {
    let entry: FeedEntry
    let feed: Feed?
    let showsFeed: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title).font(.headline).fontWeight(entry.isRead ? .regular : .semibold).lineLimit(3).foregroundStyle(entry.isRead ? .secondary : .primary)
                    if !entry.excerpt.isEmpty, entry.videoID == nil { Text(entry.excerpt).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(2) }
                    HStack(spacing: 6) {
                        if !entry.isRead { Circle().fill(Ink.accent).frame(width: 7, height: 7).accessibilityLabel(Text("Não lido")) }
                        if showsFeed, let feed { SiteIcon(url: feed.iconURL, name: feed.title, size: 15); Text(feed.title).lineLimit(1) }
                        Text(entry.publishedAt, format: .relative(presentation: .named)).layoutPriority(1)
                        if entry.durationSeconds > 0 { Text("\(entry.durationSeconds / 60) min") }
                    }
                    .font(.caption).foregroundStyle(Ink.quiet).padding(.top, 2)
                }
                Spacer(minLength: 0)
                if entry.imageURL != nil || entry.videoID != nil {
                    RemoteImage(entry.imageURL ?? entry.videoID.map(YouTube.fallbackThumbnail), maxPixel: 480) { Rectangle().fill(.primary.opacity(0.07)) }
                        .frame(width: entry.videoID != nil ? 128 : 76, height: entry.videoID != nil ? 72 : 76)
                        .continuousCorners(Radius.well)
                        .overlay { if entry.videoID != nil || entry.audioURLString != nil { Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.footnote).foregroundStyle(.white).padding(9).background(.black.opacity(0.5), in: Circle()) } }
                }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .rowHover()
        }
        .buttonStyle(.plain)
        .contextMenu {
            SaveEntryButton(entry: entry)
            Button(entry.isRead ? "Marcar como não lido" : "Marcar como lido", systemImage: entry.isRead ? "circle.inset.filled" : "checkmark") { entry.isRead.toggle(); try? app.library.context.save() }
            if let u = entry.url { ShareLink(item: u); Button("Abrir página original", systemImage: "safari") { app.openLink(u) } }
        }
        .accessibilityElement(children: .combine)
    }

    private var isPlaying: Bool { app.player.isPlaying && app.player.track?.entryKey == entry.key }

    private func open() {
        guard let audio = entry.audioURL else { app.router.push(.entry(entry.key)); return }
        if app.player.track?.entryKey == entry.key { app.player.toggle(); return }
        entry.isRead = true
        var card = CardModel(kind: .podcast, title: entry.title, subtitle: feed?.title ?? entry.author)
        card.meta.durationSeconds = entry.durationSeconds > 0 ? entry.durationSeconds : nil
        app.player.onEntryProgress = { [library = app.library] key, value in
            if let e = try? library.context.fetch(FetchDescriptor<FeedEntry>(predicate: #Predicate { $0.key == key })).first { e.progress = value }
        }
        app.player.play(Player.Track(id: UUID(), card: card, url: audio, isPreview: false, entryKey: entry.key), from: entry.progress)
        try? app.library.context.save()
    }
}

struct AddFeedView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var results: [DiscoveredFeed] = []
    @State private var searching = false
    @State private var message: String?
    @State private var followed: Set<URL> = []
    @State private var wall: ProFeature?
    /// What the person wanted to follow when the offer came up.
    @State private var waiting: DiscoveredFeed?
    @FocusState private var focused: Bool

    /// Good places to start in the person's language, then the ones anybody can enjoy.
    static let ideas: [(String, String)] = {
        let own: [(String, String)] = switch Samples.language {
        case "pt": [("Manual do Usuário", "https://manualdousuario.net")]
        case "es": [("Xataka", "https://www.xataka.com/feedburner.xml"), ("Microsiervos", "https://www.microsiervos.com")]
        case "fr": [("Korben", "https://korben.info/feed"), ("Numerama", "https://www.numerama.com")]
        case "de": [("heise online", "https://www.heise.de/rss/heise-atom.xml"), ("Netzpolitik", "https://netzpolitik.org")]
        case "it": [("Punto Informatico", "https://www.punto-informatico.it/feed/"), ("HDblog", "https://www.hdblog.it")]
        default: []
        }
        return Array((own + [("3Blue1Brown", "https://www.youtube.com/@3blue1brown"), ("The Verge", "https://www.theverge.com"), ("Daring Fireball", "https://daringfireball.net"), ("Kottke", "https://kottke.org"), ("Quanta Magazine", "https://www.quantamagazine.org")]).prefix(6))
    }()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Site, canal do YouTube ou podcast", text: $text).focused($focused).onSubmit(search).submitLabel(.search).autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never).keyboardType(.webSearch)
                            #endif
                        if searching { ProgressView().controlSize(.small) } else if !text.isEmpty { Button("Buscar", systemImage: "arrow.right.circle.fill", action: search).labelStyle(.iconOnly).font(.title2).buttonStyle(.plain).foregroundStyle(Ink.accent) }
                    }
                } footer: { Text(message ?? String(localized: "Cole o endereço de qualquer página. O Acervo encontra o feed dela.")) }
                if !results.isEmpty { Section { ForEach(results, id: \.url) { row($0) } } }
                if results.isEmpty {
                    Section("Para começar") {
                        ForEach(Self.ideas, id: \.1) { i in
                            Button { text = i.1; search() } label: { HStack(spacing: 12) { SiteIcon(url: URL(string: i.1).flatMap { URL(string: "https://\($0.host() ?? "")/favicon.ico") }, name: i.0, size: 28); Text(i.0).foregroundStyle(.primary); Spacer() }.contentShape(Rectangle()) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Seguir um feed")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 460, height: 480)
        #endif
        .onAppear { focused = true }
        .paywall($wall) { if let f = waiting { follow(f) } }
    }

    private func follow(_ f: DiscoveredFeed) {
        let mine = app.library.feeds()
        guard mine.contains(where: { $0.urlString == f.url.absoluteString }) || app.pro.access.allowsFeed(following: mine.count) else { waiting = f; focused = false; wall = .feeds; return }
        waiting = nil
        app.library.follow(f)
        withAnimation(Motion.quick) { _ = followed.insert(f.url) }
        Haptic.success.play()
    }

    private func row(_ f: DiscoveredFeed) -> some View {
        let isOn = followed.contains(f.url)
        return HStack(spacing: 12) {
            SiteIcon(url: f.iconURL, name: f.title, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.headline).lineLimit(1)
                Text(f.detail.nilIfBlank ?? f.kind.title).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(isOn ? "Seguindo" : "Seguir") { follow(f) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(isOn).fixedSize()
        }
        .padding(.vertical, 4)
    }

    private func search() {
        guard let q = text.nilIfBlank else { return }
        searching = true
        message = nil
        Task {
            let found = (try? await FeedFinder().find(q)) ?? []
            withAnimation(Motion.settle) { results = found }
            if found.isEmpty { message = app.network.isOnline ? String(localized: "Não encontramos um feed nesse endereço.") : String(localized: "Você está sem conexão.") }
            searching = false
        }
    }
}
