import AcervoDesign
import AcervoKit
import SwiftUI

extension EnvironmentValues {
    /// Another screen lies on top, so this one keeps its buttons to itself. Only the Mac keeps covered screens in place.
    @Entry var isCovered = false
}

extension View {
    /// Marks where an object lies on a shelf, so its page can grow out of it.
    @ViewBuilder func shelfSpot(_ id: UUID, isThumb: Bool = false) -> some View {
        #if os(macOS)
        modifier(ShelfSpot(id: id, isThumb: isThumb))
        #else
        self
        #endif
    }

    /// The object of a page, which comes from its shelf.
    @ViewBuilder func travels() -> some View {
        #if os(macOS)
        modifier(Travels()).zIndex(1)
        #else
        self
        #endif
    }

    /// The title of a screen that can lie in a stack.
    @ViewBuilder func pageTitle(_ text: String) -> some View {
        #if os(macOS)
        modifier(PageTitle(text: text))
        #else
        navigationTitle(text)
        #endif
    }

    /// What scrolls up dissolves before it reaches the title.
    @ViewBuilder func fadesUnderToolbar() -> some View {
        #if os(macOS)
        modifier(FadesUnderToolbar())
        #else
        self
        #endif
    }

    /// Rows light up under the pointer.
    @ViewBuilder func rowHover() -> some View {
        #if os(macOS)
        modifier(RowHover())
        #else
        self
        #endif
    }

    @ViewBuilder func comesAlong(_ part: PagePart) -> some View {
        #if os(macOS)
        modifier(ComesAlong(part: part))
        #else
        self
        #endif
    }
}

/// What surrounds the object on its page.
enum PagePart { case ground, text }

#if os(macOS)
import AppKit

/// How far a screen has come in.
struct Arrival: Equatable {
    var progress: CGFloat = 1
    /// Where the object was picked up, in the space of the desk.
    var origin: Desk.Spot?
    var isLeaving = false
}

extension EnvironmentValues {
    @Entry var arrival = Arrival()
    /// Nil on the screen at the bottom.
    @Entry var deskLayer: UUID?
}

/// The layers of the Mac window. The object that was clicked travels to its page and back to its place on the shelf.
@Observable
final class Desk {
    nonisolated static let space = "desk"

    struct Key: Hashable {
        var layer: UUID?
        var id: UUID
    }
    struct Spot: Equatable {
        var frame: CGRect
        var isThumb = false
    }

    struct Layer: Identifiable {
        let id = UUID()
        let route: Route
        var source: Key?
        var origin: Spot?
        var progress: CGFloat
        var hasStarted = false
        var isSettled = false
        var isLeaving = false

        var carriesObject: Bool { if case .item = route { true } else { false } }
        var arrival: Arrival { Arrival(progress: progress, origin: origin, isLeaving: isLeaving) }
    }

    private(set) var layers: [Layer] = []
    /// Objects that are travelling, so their place on the shelf stays empty meanwhile.
    private(set) var lifted: Set<Key> = []
    /// Cards change columns, and for a moment the one that leaves is still there next to the one that arrived.
    @ObservationIgnored private var spots: [Key: [(card: UUID, spot: Spot)]] = [:]
    @ObservationIgnored var size = CGSize.zero
    @ObservationIgnored var isStill = false
    #if DEBUG
    /// Slowed down while the motion is looked at frame by frame.
    static var speed = 1.0
    #else
    static let speed = 1.0
    #endif

    var top: Layer? { layers.last { !$0.isLeaving } }

    /// A screen fully covered by another is not drawn.
    func isHidden(_ id: UUID?) -> Bool {
        let from = id.flatMap(index).map { $0 + 1 } ?? 0
        return layers[from...].contains { $0.isSettled }
    }

    /// Screens that were already open when the window appeared do not travel.
    func start(at path: [Route]) {
        guard layers.isEmpty else { return }
        layers = path.map { Layer(route: $0, progress: 1, hasStarted: true, isSettled: true) }
    }

    func follow(_ path: [Route]) {
        let live = layers.filter { !$0.isLeaving }
        let kept = zip(live, path).prefix { $0.route == $1 }.count
        if path.count > kept {
            // A link from outside can land somewhere else entirely: what was open simply makes room.
            for l in live[kept...] { drop(l) }
            let below = path.count - 1 == kept ? (kept == 0 ? nil : live[kept - 1].id) : nil
            for r in path[kept..<(path.count - 1)] { layers.append(Layer(route: r, progress: 1, hasStarted: true, isSettled: true)) }
            var new = Layer(route: path[path.count - 1], progress: 0)
            if case .item(let id) = new.route, live.count == kept {
                let key = Key(layer: below, id: id)
                new.origin = seen(key)
                new.source = new.origin == nil ? nil : key
            }
            layers.append(new)
        } else if kept < live.count {
            let skipped = live[kept...].dropLast()
            for l in skipped { drop(l) }
            if let last = live.last { leave(last.id, straightHome: skipped.isEmpty) }
        }
    }

    /// The page is laid out, so the way there is known.
    func begin(_ id: UUID) {
        guard let i = index(id), !layers[i].hasStarted, !layers[i].isLeaving else { return }
        layers[i].hasStarted = true
        if !isStill, let s = layers[i].source { lifted.insert(s) }
        travel(id, to: 1)
    }

    /// A hand took the page: it follows, and the shelf shows underneath.
    func grab() {
        guard let id = top?.id, let i = index(id) else { return }
        prepareReturn(i)
    }

    func drag(_ amount: CGFloat) {
        guard let id = top?.id, let i = index(id) else { return }
        layers[i].progress = 1 - amount
    }

    func letGo() { if let id = top?.id { travel(id, to: 1) } }

    private func drop(_ l: Layer) {
        if let s = l.source { lifted.remove(s) }
        layers.removeAll { $0.id == l.id }
    }

    private func leave(_ id: UUID, straightHome: Bool) {
        guard let i = index(id) else { return }
        if !straightHome { layers[i].source.map { _ = lifted.remove($0) }; layers[i].source = nil }
        prepareReturn(i)
        layers[i].isLeaving = true
        travel(id, to: 0)
    }

    private func prepareReturn(_ i: Int) {
        layers[i].isSettled = false
        // The shelf may have moved since: the object goes to where its place is now, if that is in sight.
        layers[i].origin = layers[i].source.flatMap(seen)
        guard let s = layers[i].source else { return }
        if layers[i].origin == nil || isStill { lifted.remove(s) } else { lifted.insert(s) }
    }

    private func travel(_ id: UUID, to end: CGFloat) {
        guard let i = index(id) else { return }
        withAnimation((isStill ? Motion.quick : end == 1 ? Motion.flight : Motion.settle).speed(Self.speed), completionCriteria: .removed) { layers[i].progress = end } completion: { self.arrived(id, at: end) }
    }

    private func arrived(_ id: UUID, at end: CGFloat) {
        guard let i = index(id), layers[i].progress == end else { return }
        if layers[i].isLeaving {
            layers[i].source.map { _ = lifted.remove($0) }
            layers.remove(at: i)
        } else if end == 1 {
            layers[i].isSettled = true
        }
    }

    private func index(_ id: UUID) -> Int? { layers.firstIndex { $0.id == id } }

    func put(_ spot: Spot?, card: UUID, at key: Key) {
        var all = spots[key] ?? []
        let i = all.firstIndex { $0.card == card }
        if let spot { if let i { all[i].spot = spot } else { all.append((card, spot)) } } else if let i { all.remove(at: i) }
        spots[key] = all.isEmpty ? nil : all
    }

    private func seen(_ key: Key) -> Spot? {
        guard let s = spots[key]?.last?.spot, s.frame.width > 1, CGRect(origin: .zero, size: size).insetBy(dx: 0, dy: 24).intersects(s.frame) else { return nil }
        return s
    }
}

// MARK: - Views

struct DeskStack<Root: View>: View {
    let path: [Route]
    let goBack: () -> Void
    @ViewBuilder var root: () -> Root
    @State private var desk = Desk()
    @State private var title = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            root()
                .environment(\.isCovered, !path.isEmpty)
                .environment(\.arrival, Arrival())
                .modifier(Underneath(push: push(above: nil), isHidden: desk.isHidden(nil), isOnTop: path.isEmpty))
            ForEach(desk.layers) { l in
                RouteView(route: l.route)
                    .modifier(SlidesIn(progress: l.progress, isOn: !l.carriesObject, isStill: reduceMotion))
                    .environment(\.isCovered, desk.top?.id != l.id)
                    .environment(\.arrival, l.arrival)
                    .environment(\.deskLayer, l.id)
                    .modifier(Underneath(push: push(above: l.id), isHidden: desk.isHidden(l.id), isOnTop: desk.top?.id == l.id))
                    .task { await start(l) }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .coordinateSpace(.named(Desk.space))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { desk.size = $0 }
        .environment(desk)
        .background(BackGestures(desk: desk, canGoBack: { !path.isEmpty }, goBack: goBack))
        .background { if !path.isEmpty { escape } }
        .toolbar {
            if !path.isEmpty { ToolbarItem(placement: .navigation) { Button("Voltar", systemImage: "chevron.backward", action: goBack).help(Text("Voltar")) } }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onPreferenceChange(PageTitleKey.self) { title = $0 ?? "" }
        .navigationTitle(title)
        .onAppear { desk.start(at: path) }
        .onChange(of: path) { _, new in desk.isStill = reduceMotion; desk.follow(new) }
    }

    /// Pages with an object leave once it is measured. This starts the others, and any page whose object never shows up.
    private func start(_ l: Desk.Layer) async {
        if l.carriesObject { try? await Task.sleep(for: .milliseconds(140)) } else { await Task.yield() }
        desk.begin(l.id)
    }

    /// Going deeper pushes the screen underneath aside a little.
    private func push(above id: UUID?) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let from = id.flatMap { i in desk.layers.firstIndex { $0.id == i } }.map { $0 + 1 } ?? 0
        guard from < desk.layers.count, !desk.layers[from].carriesObject else { return 0 }
        return desk.layers[from].progress
    }

    /// The first Esc ends what is being typed, the next one goes back.
    private var escape: some View {
        Button("Voltar") {
            if let w = NSApp.keyWindow, w.firstResponder is NSTextView { w.makeFirstResponder(nil) } else { goBack() }
        }
        .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
    }
}

private nonisolated struct PageTitleKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = nextValue() ?? value }
}

/// With several screens in place, only the one on top names the window.
struct PageTitle: ViewModifier {
    let text: String
    @Environment(\.isCovered) private var isCovered
    @Environment(Desk.self) private var desk: Desk?
    func body(content: Content) -> some View {
        if desk == nil { content.navigationTitle(text) } else { content.preference(key: PageTitleKey.self, value: isCovered ? nil : text) }
    }
}

private struct Underneath: ViewModifier {
    let push: CGFloat
    let isHidden: Bool
    let isOnTop: Bool
    func body(content: Content) -> some View {
        content
            .offset(x: -28 * push)
            .opacity(isHidden ? 0 : 1)
            .transaction(value: isHidden) { $0.animation = nil }
            .allowsHitTesting(isOnTop)
            .accessibilityHidden(!isOnTop)
    }
}

/// Reading, watching and feeds come in from the side they are pushed from.
private struct SlidesIn: ViewModifier, Animatable {
    var progress: CGFloat
    let isOn: Bool
    let isStill: Bool
    nonisolated var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let p = isOn ? progress : 1
        content
            .offset(x: isStill ? 0 : (1 - p) * 64)
            .opacity(min(1, max(0, p * 1.25)))
            .background { if isOn { Ink.desk.opacity(min(1, max(0, p * 1.6))).ignoresSafeArea() } }
    }
}

/// The object on its page: starts exactly over its place on the shelf and grows into the page.
struct Travels: ViewModifier {
    @Environment(Desk.self) private var desk: Desk?
    @Environment(\.arrival) private var arrival
    @Environment(\.deskLayer) private var layer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var home: CGRect?

    func body(content: Content) -> some View {
        content
            .modifier(Flight(progress: arrival.progress, origin: reduceMotion ? nil : arrival.origin, home: home, isStill: reduceMotion))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Desk.space)) } action: { home = $0 }
            .onChange(of: home != nil, initial: true) { _, known in if known, let id = layer { desk?.begin(id) } }
    }
}

private struct Flight: ViewModifier, Animatable {
    var progress: CGFloat
    let origin: Desk.Spot?
    let home: CGRect?
    let isStill: Bool
    nonisolated var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let p = progress, from = start
        content
            .scaleEffect(from.map { $0.width / max(1, home?.width ?? 1) + (1 - $0.width / max(1, home?.width ?? 1)) * p } ?? (isStill ? 1 : 0.94 + 0.06 * p))
            .offset(x: from.map { ($0.midX - (home?.midX ?? 0)) * (1 - p) } ?? 0, y: from.map { ($0.midY - (home?.midY ?? 0)) * (1 - p) } ?? 0)
            .opacity(home == nil ? 0 : from == nil ? min(1, max(0, p * 1.3)) : 1)
    }

    /// Where the object itself was, without the caption under it. Rows show it fitted in a square.
    private var start: CGRect? {
        guard let o = origin, let home, home.width > 1 else { return nil }
        let ratio = home.height / home.width
        guard o.isThumb else { return CGRect(x: o.frame.minX, y: o.frame.minY, width: o.frame.width, height: o.frame.width * ratio) }
        let w = o.frame.width / max(1, ratio), h = w * ratio
        return CGRect(x: o.frame.midX - w / 2, y: o.frame.midY - h / 2, width: w, height: h)
    }
}

/// Comes in once the object is on its way and is gone before it gets back.
struct ComesAlong: ViewModifier {
    let part: PagePart
    @Environment(\.arrival) private var arrival
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View { content.modifier(Follows(progress: arrival.progress, part: part, isStill: reduceMotion)) }
}

private struct Follows: ViewModifier, Animatable {
    var progress: CGFloat
    let part: PagePart
    let isStill: Bool
    nonisolated var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let p = progress
        switch part {
        case .ground: content.opacity(min(1, max(0, p / 0.75)))
        case .text: content.opacity(min(1, max(0, (p - 0.35) / 0.6))).offset(y: isStill ? 0 : (1 - p) * 26)
        }
    }
}

/// Remembers where an object lies, and leaves its place empty while it is away.
struct ShelfSpot: ViewModifier {
    let id: UUID
    var isThumb = false
    @Environment(Desk.self) private var desk: Desk?
    @Environment(\.deskLayer) private var layer
    @State private var card = UUID()

    func body(content: Content) -> some View {
        let key = Desk.Key(layer: layer, id: id)
        content
            // Cards hide only their object and keep the caption, so they do it themselves.
            .opacity(isThumb && desk?.lifted.contains(key) == true ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Desk.space)) } action: { desk?.put(Desk.Spot(frame: $0, isThumb: isThumb), card: card, at: key) }
            .onDisappear { desk?.put(nil, card: card, at: key) }
    }
}

/// The system blurs what passes under the toolbar with one band per scroll view. With two screens on top of each other
/// it keeps the colour of the old one and swaps it late, in a flash. Fading the content itself leaves nothing behind.
private struct FadesUnderToolbar: ViewModifier {
    @Environment(Desk.self) private var desk: Desk?
    func body(content: Content) -> some View {
        if desk == nil { content } else {
            content
                .scrollEdgeEffectHidden(true, for: .all)
                .mask {
                    GeometryReader { g in
                        let bar = g.safeAreaInsets.top
                        VStack(spacing: 0) {
                            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.12), location: 0.6), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: bar)
                            Rectangle()
                        }
                        .ignoresSafeArea()
                    }
                }
        }
    }
}

private struct RowHover: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .background { RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Ink.veil).opacity(over ? 1 : 0).padding(.horizontal, -10) }
            .onHover { on in withAnimation(Motion.press) { over = on } }
    }
}

// MARK: - Hands

/// Two fingers to the right bring the last screen back, and it follows them. The side button of a mouse does it at once.
private struct BackGestures: NSViewRepresentable {
    let desk: Desk
    let canGoBack: () -> Bool
    let goBack: () -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.desk = desk; v.canGoBack = canGoBack; v.goBack = goBack }
    static func dismantleNSView(_ v: Probe, coordinator: ()) { v.stop() }

    final class Probe: NSView {
        var desk: Desk?
        var canGoBack: () -> Bool = { false }
        var goBack: () -> Void = {}
        private var monitor: Any?
        private var phase = Phase.idle
        private var amount: CGFloat = 0, speed: CGFloat = 0, last: TimeInterval = 0

        private enum Phase: Equatable { case idle, feeling(CGFloat, CGFloat), holding, spent }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseUp]) { [weak self] e in
                nonisolated(unsafe) let event = e
                return MainActor.assumeIsolated { self?.take(event) == true } ? nil : e
            }
        }

        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

        private func isMine(_ e: NSEvent) -> Bool {
            guard let window, window.attachedSheet == nil else { return false }
            #if DEBUG
            // Events made by a test belong to no window and carry a place on the screen.
            if e.window == nil { return bounds.contains(convert(window.convertPoint(fromScreen: e.locationInWindow), from: nil)) }
            #endif
            return e.window === window && bounds.contains(convert(e.locationInWindow, from: nil))
        }

        /// True when the event was used here and nobody else should see it.
        func take(_ e: NSEvent) -> Bool {
            if e.type == .otherMouseUp {
                guard e.buttonNumber == 3, isMine(e), canGoBack() else { return false }
                goBack()
                return true
            }
            if e.phase.contains(.began) {
                phase = NSEvent.isSwipeTrackingFromScrollEventsEnabled && isMine(e) && canGoBack() ? .feeling(0, 0) : .idle
            }
            // What is left of the swipe after the fingers are gone belongs to it.
            if !e.momentumPhase.isEmpty { return phase == .spent }
            switch phase {
            case .idle, .spent: return false
            case .feeling(let x, let y):
                if e.phase.contains(.ended) || e.phase.contains(.cancelled) { phase = .idle; return false }
                let dx = x + e.scrollingDeltaX, dy = y + e.scrollingDeltaY
                guard abs(dx) + abs(dy) > 7 else { phase = .feeling(dx, dy); return false }
                guard dx > abs(dy) * 1.6, !somethingScrollsSideways(under: e) else { phase = .idle; return false }
                phase = .holding; amount = 0; speed = 0; last = e.timestamp
                desk?.grab()
                return true
            case .holding:
                if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                    phase = .spent
                    if e.phase.contains(.ended), amount + speed * 0.18 > 0.42 { goBack() } else { desk?.letGo() }
                    // The view under the pointer saw this gesture start, so it also sees it end.
                    return false
                }
                let step = e.scrollingDeltaX / max(320, bounds.width * 0.6), dt = max(1 / 240, e.timestamp - last)
                amount = min(1, max(0, amount + step)); speed = speed * 0.6 + step / dt * 0.4; last = e.timestamp
                desk?.drag(amount)
                return true
            }
        }

        private func somethingScrollsSideways(under e: NSEvent) -> Bool {
            var v = window?.contentView?.superview?.hitTest(e.locationInWindow)
            while let now = v {
                if let s = now as? NSScrollView, let d = s.documentView, d.frame.width > s.contentView.bounds.width + 1, s.contentView.bounds.minX > d.frame.minX + 1 { return true }
                v = now.superview
            }
            return false
        }
    }
}
#endif
