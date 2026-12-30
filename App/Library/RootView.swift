import AcervoDesign
import AcervoKit
import StoreKit
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var phase
    @Environment(\.requestReview) private var requestReview
    /// The opening plays once per launch, not for every window.
    private static var hasOpened = false
    @State private var isOpening = !RootView.hasOpened
    @State private var isBuilt = RootView.hasOpened

    var body: some View {
        @Bindable var router = app.router
        ZStack {
            Group {
                #if os(macOS)
                // Its toolbar belongs to the window and would show over the introduction.
                if isBuilt, app.preferences.hasOnboarded { WideShell() } else {
                    Ink.desk.ignoresSafeArea()
                        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                        .toolbar(removing: .title)
                }
                #else
                if !isBuilt { Ink.desk.ignoresSafeArea() } else if sizeClass == .compact { CompactShell() } else { WideShell() }
                #endif
            }
            .overlay(alignment: .bottom) { ToastHost() }
            .allowsHitTesting(!app.isLocked && app.preferences.hasOnboarded)
            .accessibilityHidden(app.isLocked || !app.preferences.hasOnboarded)

            if isBuilt, !app.preferences.hasOnboarded { OnboardingView().transition(.opacity).zIndex(2) }
            if app.isLocked { LockView().transition(.opacity).zIndex(3) }
            if isOpening {
                OpeningView { isBuilt = true } onEnd: { endOpening() }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    .zIndex(4)
            }
        }
        .tint(Ink.accent)
        // A screen with its own paper, like the reader, has the last word.
        .transformPreference(PreferredColorSchemeKey.self) { [scheme = app.preferences.appearance.scheme] in $0 = $0 ?? scheme }
        .onChange(of: sizeClass, initial: true) { _, new in
            #if os(iOS)
            router.isCompact = new == .compact
            #else
            router.isCompact = false
            #endif
        }
        .sheet(item: $router.sheet) { SheetContent(kind: $0) }
        .alert(app.alert ?? "", isPresented: Binding { app.alert != nil } set: { if !$0 { app.alert = nil } }) { Button("OK") {} }
        .onOpenURL {
            // Someone who came for one thing goes straight to it.
            endOpening()
            app.handle($0)
        }
        .onChange(of: app.reviewAsks) { Task { try? await Task.sleep(for: .seconds(1.6)); if router.sheet == nil { requestReview() } } }
        .task(id: isBuilt) { if isBuilt { await app.launch() } }
        .onChange(of: phase) { old, new in
            if new == .active, old != .active { app.becameActive() }
            if new == .background, app.preferences.locks { app.isLocked = true }
        }
    }

    private func endOpening() {
        guard isOpening else { return }
        Self.hasOpened = true
        isBuilt = true
        withAnimation(.easeOut(duration: 0.22)) { isOpening = false }
    }
}

struct SheetContent: View {
    let kind: SheetKind
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            switch kind {
            case .add(let text): AddView(initialText: text)
            case .catalog(let q): CatalogSheet(query: q)
            // Creating may ask for Pro. Editing and leaving what already exists never does.
            case .editCollection(let id): ProGate(feature: .collections) { id != nil || $0.pro.access.allowsCollection(owned: $0.library.ownedCollectionCount) } content: { CollectionEditor(id: id) }
            case .editSmart(let id): ProGate(feature: .smart) { id != nil || $0.pro.access.allowsSmartCollection } content: { SmartEditor(id: id) }
            case .shareCollection(let id): ProGate(feature: .sharing) { $0.pro.access.allowsSharing(isAlreadyShared: $0.library.collection(id)?.isShared == true) } content: { ShareCollectionView(id: id) }
            case .ask(let id): AskView(itemID: id)
            case .addFeed: AddFeedView()
            case .importer: ImportView()
            case .settings: SettingsSheet()
            case .libraryCard: LibraryCardView()
            case .rediscover: RediscoverView()
            case .nowPlaying: NowPlayingView()
            case .paywall(let f): PaywallView(feature: f)
            }
        }
        .environment(app)
        .modelContainer(app.library.container)
        .tint(Ink.accent)
        .preferredColorScheme(app.preferences.appearance.scheme)
    }
}

// MARK: iPhone

struct CompactShell: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var router = app.router
        TabView(selection: $router.tab) {
            Tab("Biblioteca", systemImage: "books.vertical", value: AppTab.library) { stack(.library) { LibraryView(scope: .all) } }
            Tab("Feeds", systemImage: "dot.radiowaves.up.forward", value: AppTab.feeds) { stack(.feeds) { FeedsView() } }
            Tab("Coleções", systemImage: "square.stack", value: AppTab.collections) { stack(.collections) { CollectionsView() } }
            Tab(value: AppTab.search, role: .search) { stack(.search) { SearchView().modifier(LibrarySearchField()) } }
        }
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessory())
        #endif
    }

    private func stack(_ tab: AppTab, @ViewBuilder root: @escaping () -> some View) -> some View {
        RoutedStack(path: app.router.path(for: tab), root: root)
    }
}

#if os(iOS)
private struct MiniPlayerAccessory: ViewModifier {
    @Environment(AppModel.self) private var app
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: app.player.track != nil) { MiniPlayer() }
        } else if app.player.track != nil {
            content.tabViewBottomAccessory { MiniPlayer() }
        } else {
            content
        }
    }
}
#endif

struct RouteView: View {
    let route: Route
    var zoom: Namespace.ID?

    var body: some View {
        switch route {
        case .item(let id): ItemDetailView(id: id).zoomDestination(id, zoom)
        case .reader(let id): ItemReader(id: id)
        case .entry(let key): EntryReader(key: key)
        case .scope(let s): LibraryView(scope: s)
        case .feed(let id): FeedsView(feedID: id)
        }
    }
}

/// One stack definition for every tab and for the wide layout. The Mac has its own, `DeskStack`.
struct RoutedStack<Root: View>: View {
    @Binding var path: [Route]
    @ViewBuilder var root: () -> Root
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            root()
                .navigationDestination(for: Route.self) { RouteView(route: $0, zoom: zoom) }
        }
        .environment(\.zoomSpace, zoom)
    }
}

extension EnvironmentValues { @Entry var zoomSpace: Namespace.ID? }

extension View {
    @ViewBuilder func zoomSource(_ id: UUID, _ space: Namespace.ID?) -> some View {
        #if os(iOS)
        if let space { matchedTransitionSource(id: id, in: space) } else { self }
        #else
        self
        #endif
    }

    @ViewBuilder func zoomDestination(_ id: UUID, _ space: Namespace.ID?) -> some View {
        #if os(iOS)
        if let space { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
        #else
        self
        #endif
    }

    /// Said out loud on the main screens, or the iPad keeps the small title of the screen it came from.
    @ViewBuilder func largeTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

// MARK: iPad and Mac

struct WideShell: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar().navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            stack
            .safeAreaInset(edge: .bottom) {
                if app.player.track != nil {
                    MiniPlayer().padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: 460).glassEffect(.regular.tint(Ink.desk.opacity(0.72)).interactive(), in: .capsule).padding(.bottom, 12).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.settle, value: app.player.track != nil)
        }
    }

    #if os(macOS)
    /// Sections trade places in a breath: the new one rises a few points while the old one fades.
    private var stack: some View {
        let router = app.router, shown = AnyHashable([AnyHashable(router.place), router.place == .catalogs ? AnyHashable(router.catalogQuery) : nil])
        // Read here and not inside the stack: the section that leaves would follow the router too, and show the new one before its time.
        let place = router.place ?? .scope(.all), query = router.catalogQuery
        return ZStack {
            DeskStack(path: router.widePath, goBack: { router.pop() }) { PlaceView(place: place, catalogQuery: query) }
                .id(shown)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : 10)), removal: .opacity))
        }
        .animation(Motion.quick, value: shown)
        // Halfway through, both sections are translucent. Without a ground of its own the grey of the window flashes through.
        .background { Ink.desk.ignoresSafeArea() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
    #else
    private var stack: some View {
        @Bindable var router = app.router
        return RoutedStack(path: $router.widePath) { PlaceView(place: router.place ?? .scope(.all), catalogQuery: router.catalogQuery) }
    }
    #endif
}

private struct PlaceView: View {
    let place: Place
    let catalogQuery: CatalogQuery

    var body: some View {
        switch place {
        case .scope(let s): LibraryView(scope: s).id(s)
        case .feeds: FeedsView()
        case .feed(let id): FeedsView(feedID: id).id(id)
        case .collections: CollectionsView()
        case .search: SearchView().modifier(LibrarySearchField())
        case .catalogs: CatalogView(query: catalogQuery).id(catalogQuery)
        }
    }
}

// MARK: Toast

struct ToastHost: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let t = app.toast {
            HStack(spacing: 12) {
                if t.isArrival { Image(systemName: "checkmark.circle.fill").foregroundStyle(Ink.accent).imageScale(.large).symbolEffect(.bounce, options: .nonRepeating, value: t.id) }
                Text(t.text).font(.subheadline.weight(.medium)).lineLimit(2)
                if let undo = t.undo {
                    Button("Desfazer") { undo(); app.dismissToast(); Haptic.tick.play() }.font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent).buttonStyle(.plain)
                } else if let id = t.itemID {
                    Menu {
                        CollectionPicker(items: [app.library.item(id)].compactMap(\.self))
                    } label: {
                        Text("Coleção").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                    }
                    .menuStyle(.button).buttonStyle(.plain).fixedSize()
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 20)
            .padding(.bottom, app.router.isCompact ? 66 : 22)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .id(t.id)
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app
    @State private var failed = false

    var body: some View {
        ZStack {
            Rectangle().fill(Ink.desk).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Ink.quiet)
                Text("Biblioteca trancada").font(.title3.weight(.semibold))
                Button("Destrancar") { Task { await unlock() } }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
                if failed { Text("Não foi possível confirmar que é você.").font(.footnote).foregroundStyle(Ink.quiet) }
            }
        }
        .task { await unlock() }
    }

    private func unlock() async {
        failed = false
        if await Biometrics.confirm() { withAnimation(Motion.quick) { app.isLocked = false } } else { failed = true }
    }
}
