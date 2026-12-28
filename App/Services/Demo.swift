#if DEBUG
import AcervoDesign
import AcervoKit
import SwiftUI

/// Fills a test library with real links. Runs only with ACERVO_DEMO in the environment.
enum Demo {
    private static let links: [(String, [String])] = [
        ("https://music.apple.com/br/album/clube-da-esquina/1473446573", ["mpb"]),
        ("https://www.youtube.com/watch?v=aircAruvnKk", ["matemática"]),
        ("https://letterboxd.com/film/city-of-god/", ["cinema"]),
        ("https://www.amazon.com.br/dp/8595084742", ["fantasia"]),
        ("https://store.steampowered.com/app/1145350/Hades_II/", ["jogos"]),
        ("https://pt.wikipedia.org/wiki/Biblioteca_de_Alexandria", ["história"]),
        ("https://github.com/swiftlang/swift", ["swift"]),
        ("https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l", []),
        ("https://podcasts.apple.com/us/podcast/99-invisible/id394775318", ["design"]),
        ("https://www.apple.com/airpods-pro/", ["comprar"]),
        ("https://linear.app", ["ferramentas"]),
        ("https://paulgraham.com/greatwork.html", ["ensaio"]),
        ("https://music.apple.com/us/album/abbey-road-remastered/1441164426", ["rock"]),
        ("https://letterboxd.com/film/in-the-mood-for-love/", ["cinema"]),
        ("https://www.theguardian.com/technology/2024/jan/16/the-tyranny-of-the-algorithm-why-every-coffee-shop-looks-the-same", ["design"]),
        ("https://store.steampowered.com/app/504230/Celeste/", ["jogos"]),
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw", ["internet"]),
        ("https://openlibrary.org/works/OL27482W/The_Hobbit", ["fantasia"]),
    ]

    /// ACERVO_HOMECOMING=found|nothing|failed stands in for iCloud, which tests do not have.
    static func homecoming(_ app: AppModel) async -> CloudSync.Homecoming? {
        guard let kind = ProcessInfo.processInfo.environment["ACERVO_HOMECOMING"] else { return nil }
        try? await Task.sleep(for: .seconds(4))
        return switch kind {
        case "found": .found(items: app.library.itemCount, collections: app.library.collections().count)
        case "failed": .failed(String(localized: "Sem conexão. Suas mudanças estão guardadas e vão subir depois."))
        default: .nothing
        }
    }

    static func fill(_ app: AppModel) async {
        app.preferences.hasOnboarded = true
        let lib = app.library
        for l in (ProcessInfo.processInfo.environment["ACERVO_SAVE"] ?? "").split(separator: " ") { if let u = URL(string: String(l)) { lib.save(Capture(url: u)) } }
        guard lib.allItems().isEmpty else { return }
        let trip = lib.createCollection(name: "Fim de semana", symbol: "sofa")
        let study = lib.createCollection(name: "Estudar", symbol: "graduationcap")
        lib.createCollection(name: "Trilha sonora", symbol: "headphones", rule: SmartRule(kinds: [.music, .podcast]))
        for (i, l) in links.enumerated() {
            let shelf = [0, 2, 4, 13, 15].contains(i) ? trip.id : [1, 5, 11].contains(i) ? study.id : nil
            lib.save(Capture(url: URL(string: l.0)!, tags: l.1, collectionID: shelf, isLater: i % 5 == 1, createdAt: .now.addingTimeInterval(Double(-i) * 40_000)))
        }
        lib.save(Capture(text: "Ideias para a sala\nPintar a parede do fundo de verde escuro. Trocar a luminária por uma de papel. Medir a estante antes de comprar.", tags: ["casa"], createdAt: .now.addingTimeInterval(-60_000)))
        lib.save(Capture(text: "func masonry(_ items: [Item], columns: Int) -> [[Item]] {\n    var out = Array(repeating: [Item](), count: columns)\n    for (i, item) in items.enumerated() {\n        out[i % columns].append(item)\n    }\n    return out\n}", tags: ["swift"], createdAt: .now.addingTimeInterval(-150_000)))
        for f in ["https://manualdousuario.net", "https://www.youtube.com/@3blue1brown", "https://daringfireball.net"] {
            if let d = try? await FeedFinder().find(f).first { lib.follow(d) }
        }
        await lib.refresh()
    }

    #if os(macOS)
    /// The app draws its own window to a file, so tests never need to record the screen.
    /// Moves through the app and draws the window along the way, or times the frames when `pace` is asked for.
    /// `acervo://film?do=item|back|later|feeds|reader&slow=5&n=8&every=260`
    static func film(_ url: URL) {
        let q = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard let home = ProcessInfo.processInfo.environment["ACERVO_HOME"], let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.height > 200 }), let view = window.contentView?.superview else { return }
        let app = AppModel.shared, router = app.router
        Desk.speed = 1 / (Double(q["slow"] ?? "") ?? 1)
        func act(_ what: String) {
            let shown = app.library.allItems().filter { !$0.isArchived }.sorted { $0.createdAt > $1.createdAt }
            switch what {
            case "back": router.pop()
            case "reader": if let i = shown.first(where: { $0.kind == .article }) { router.push(.reader(i.id)) }
            case "feeds": router.place = .feeds
            case "collections": router.place = .collections
            case "catalogs": router.place = .catalogs
            case "library": router.place = .scope(.all)
            case "list": app.preferences.layout = app.preferences.layout == .list ? .objects : .list
            case "esc", "return":
                let c = what == "esc" ? "\u{1B}" : "\r"
                let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: what == "esc" ? 53 : 36)
                if let key { _ = window.performKeyEquivalent(with: key) }
            case "swipe": swipe(in: window, finishes: q["finish"] != "0")
            default: if let i = q["kind"].flatMap({ k in shown.first { $0.kindRaw == k } }) ?? shown.dropFirst(Int(q["nth"] ?? "") ?? 0).first { router.push(.item(i.id)) }
            }
        }
        if q["pace"] != nil {
            // Beats every 2 ms on the main thread. A gap between beats is time in which no frame could be made.
            let clock = Pace()
            let timer = Timer(timeInterval: 0.002, repeats: true) { _ in MainActor.assumeIsolated { clock.times.append(CACurrentMediaTime()) } }
            RunLoop.main.add(timer, forMode: .common)
            Task {
                try? await Task.sleep(for: .milliseconds(200)); clock.times = []; act(q["do"] ?? "item")
                try? await Task.sleep(for: .milliseconds(800)); timer.invalidate()
                let d = zip(clock.times.dropFirst(), clock.times).map { ($0 - $1) * 1000 }
                let line = "\(q["do"] ?? "item"): longest \(d.max().map { Int($0) } ?? 0) ms, gaps over 12 ms: \(d.filter { $0 > 12 }.map { Int($0) }) of \(d.count) beats\n"
                let file = URL(filePath: home).appending(path: "pace.txt")
                try? ((try? String(contentsOf: file, encoding: .utf8)) ?? "").appending(line).write(to: file, atomically: true, encoding: .utf8)
            }
            return
        }
        Task {
            var frames: [NSBitmapImageRep] = []
            act(q["do"] ?? "item")
            for _ in 0..<(Int(q["n"] ?? "") ?? 8) {
                try? await Task.sleep(for: .milliseconds(Int(q["every"] ?? "") ?? 260))
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                frames.append(rep)
            }
            for (i, f) in frames.enumerated() { try? f.representation(using: .png, properties: [:])?.write(to: URL(filePath: home).appending(path: "film-\(String(format: "%02d", i)).png")) }
            try? "\(router.widePath.count) \(window.title)".write(to: URL(filePath: home).appending(path: "film.txt"), atomically: true, encoding: .utf8)
            Desk.speed = 1
        }
    }

    private final class Pace { var times: [CFTimeInterval] = [] }

    /// The scroll events of two fingers going right, handed to this app only.
    private static func swipe(in window: NSWindow, finishes: Bool) {
        let c = window.convertPoint(toScreen: NSPoint(x: window.frame.width * 0.6, y: window.frame.height * 0.4)), top = NSScreen.screens.first?.frame.height ?? 0
        func send(_ dx: Double, _ phase: Int64) {
            guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return }
            e.location = CGPoint(x: c.x, y: top - c.y)
            e.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            e.setIntegerValueField(CGEventField(rawValue: 91)!, value: Int64(window.windowNumber))
            e.setIntegerValueField(CGEventField(rawValue: 92)!, value: Int64(window.windowNumber))
            if let n = NSEvent(cgEvent: e) { NSApp.postEvent(n, atStart: false) }
        }
        Task {
            send(0, 1)
            for _ in 0..<(finishes ? 16 : 5) { send(24, 2); try? await Task.sleep(for: .milliseconds(Int(40 / Desk.speed / 4))) }
            send(0, 4)
        }
    }

    static func snapshot(_ url: URL) {
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let home = ProcessInfo.processInfo.environment["ACERVO_HOME"], let window = NSApp.windows.filter({ $0.isVisible && $0.frame.height > 200 }).max(by: { $0.orderedIndex > $1.orderedIndex }) else { return }
        if let w = q.first(where: { $0.name == "w" })?.value.flatMap(Double.init), let h = q.first(where: { $0.name == "h" })?.value.flatMap(Double.init) { window.setContentSize(NSSize(width: w, height: h)); return }
        if q.contains(where: { $0.name == "tray" }) {
            func button(in v: NSView?) -> NSStatusBarButton? { v.flatMap { ($0 as? NSStatusBarButton) ?? $0.subviews.lazy.compactMap(button).first } }
            // Opening a link brings the main window forward, so the click waits for that to end.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                NSApp.windows.lazy.compactMap { button(in: $0.contentView) }.first?.performClick(nil)
                try? await Task.sleep(for: .milliseconds(600))
                if let u = URL(string: "acervo://shot") { snapshot(u) }
                // Glass is not drawn by the view itself, so the content is drawn again on a plain backdrop.
                for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    let v = NSHostingView(rootView: TrayPanel {}.background(Ink.desk).environment(AppModel.shared).modelContainer(AppModel.shared.library.container).tint(Ink.accent))
                    v.appearance = NSAppearance(named: look)
                    let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
                    w.isReleasedWhenClosed = false
                    w.contentView = v
                    v.layoutSubtreeIfNeeded()
                    try? await Task.sleep(for: .milliseconds(400))
                    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: home).appending(path: "tray-\(name).png"))
                }
            }
            return
        }
        try? NSApp.windows.map { "\(type(of: $0)) \($0.isVisible) \($0.frame)" }.joined(separator: "\n").write(to: URL(filePath: home).appending(path: "windows.txt"), atomically: true, encoding: .utf8)
        for (n, w) in NSApp.windows.filter({ $0.isVisible }).enumerated() {
            guard let view = w.contentView?.superview ?? w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: home).appending(path: "window-\(n).png"))
        }
    }
    #endif
}
#endif
