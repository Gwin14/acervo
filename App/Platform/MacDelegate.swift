#if os(macOS)
import AcervoDesign
import AcervoKit
import AppKit
import Carbon.HIToolbox
import CloudKit
import SwiftUI

final class MacDelegate: NSObject, NSApplicationDelegate {
    private var tray: TrayController?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        if CloudSync.isEntitled { NSApp.registerForRemoteNotifications() }
        applyPreferences()
        observe()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !AppModel.shared.preferences.showsMenuBar }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { AppModel.shared.join(metadata) }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(AppModel.shared.handle) }

    /// Services menu in every app: "Guardar no Acervo".
    @objc func saveSelection(_ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        if let s = board.string(forType: .URL) ?? board.string(forType: .string) { AppModel.shared.save(text: s) }
    }

    private func observe() {
        withObservationTracking {
            _ = AppModel.shared.preferences.showsMenuBar
            _ = AppModel.shared.preferences.usesHotKey
        } onChange: { [weak self] in
            Task { @MainActor in self?.applyPreferences(); self?.observe() }
        }
    }

    private func applyPreferences() {
        let p = AppModel.shared.preferences
        if p.showsMenuBar { if tray == nil { tray = TrayController() } } else { tray?.remove(); tray = nil }
        hotKey = p.usesHotKey ? HotKey { [weak self] in
            if let tray = self?.tray { tray.toggle() } else { NSApp.activate(); MainWindow.show(); AppModel.shared.router.sheet = .add(text: nil) }
        } : nil
    }
}

enum MainWindow {
    static var open: (() -> Void)?
    static var settings: (() -> Void)?
    static func show() {
        NSApp.activate()
        open?()
    }
    static func showSettings() {
        NSApp.activate()
        settings?()
    }
}

/// Keeps a way to reopen the window after it was closed.
struct OpensMainWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    func body(content: Content) -> some View {
        content.onAppear {
            MainWindow.open = { openWindow(id: "main") }
            MainWindow.settings = { openSettings() }
        }
    }
}

// MARK: Tray

/// Menu bar icon. Click to open, or drop a link, text or picture on it.
final class TrayController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = TrayWindow()
    private var closedAt = Date.distantPast

    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "books.vertical.fill", accessibilityDescription: "Acervo")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        if let button = item.button {
            let drop = DropCatcher(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onDrop = { [weak self] in self?.receive($0) }
            button.addSubview(drop)
        }
        let root = TrayPanel { [weak self] in self?.close() }
            .glassEffect(.regular.tint(Ink.desk.opacity(0.6)), in: .rect(cornerRadius: Radius.panel))
            .environment(AppModel.shared)
            .modelContainer(AppModel.shared.library.container)
            .tint(Ink.accent)
        panel.contentViewController = NSHostingController(rootView: root)
        panel.onResign = { [weak self] in self?.close() }
    }

    func remove() { panel.orderOut(nil); NSStatusBar.system.removeStatusItem(item) }

    /// Clicking the icon first takes the focus away, which closes the panel. That click must not open it again.
    @objc func toggle() {
        if panel.isVisible { close(); return }
        guard Date.now.timeIntervalSince(closedAt) > 0.25 else { return }
        open()
    }

    private func open() {
        guard !panel.isVisible, let anchor = item.button?.window?.frame, let screen = item.button?.window?.screen ?? .main else { return }
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size, area = screen.visibleFrame
        // An icon hidden by a crowded menu bar has no useful place: the panel then goes to the corner.
        let wanted = area.minX...area.maxX ~= anchor.midX && anchor.minY >= area.maxY - 4 ? anchor.midX - size.width / 2 : area.maxX
        let x = min(max(wanted, area.minX + 8), area.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x, y: area.maxY - size.height - 6, width: size.width, height: size.height), display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        item.button?.highlight(true)
        AppModel.shared.router.trayOpens += 1
    }

    private func close() {
        guard panel.isVisible else { return }
        closedAt = .now
        panel.orderOut(nil)
        item.button?.highlight(false)
    }

    private func receive(_ board: NSPasteboard) {
        let app = AppModel.shared
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            for f in files { if let d = try? Data(contentsOf: f), NSImage(data: d) != nil { app.save(Capture(title: f.deletingPathExtension().lastPathComponent), image: d) } }
        } else if let s = board.string(forType: .URL) ?? board.string(forType: .string) { app.save(text: s) }
        else if let d = board.data(forType: .png) ?? board.data(forType: .tiff) { app.save(Capture(), image: d) }
        open()
    }

    private final class DropCatcher: NSView {
        var onDrop: ((NSPasteboard) -> Void)?
        override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.URL, .string, .fileURL, .png, .tiff]) }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { (superview as? NSStatusBarButton)?.highlight(true); return .copy }
        override func draggingExited(_ sender: (any NSDraggingInfo)?) { (superview as? NSStatusBarButton)?.highlight(false) }
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            (superview as? NSStatusBarButton)?.highlight(false)
            onDrop?(sender.draggingPasteboard)
            return true
        }
    }
}

/// Takes the keyboard without bringing the app forward, so the person stays where they were.
private final class TrayWindow: NSPanel {
    var onResign: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .transient, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onResign?() }
    override func resignKey() { super.resignKey(); onResign?() }
}

struct TrayPanel: View {
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var landed: UUID?
    @FocusState private var focused: Bool

    var body: some View {
        let recent = Array(app.library.allItems().filter { !$0.isArchived }.prefix(4))
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                TextField("Cole um link ou escreva", text: $text).textFieldStyle(.plain).focused($focused).onSubmit(save)
                if text.isEmpty { Button("Guardar cópia") { app.pasteIntoLibrary(); land() }.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small) } else {
                    Button(action: save) { Image(systemName: "return").font(.caption.weight(.semibold)) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Ink.accentFill).controlSize(.small).accessibilityLabel(Text("Guardar"))
                }
            }
            .padding(12)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
            if recent.isEmpty {
                Text("Arraste um link até o ícone na barra de menus.").font(.callout).foregroundStyle(Ink.quiet)
            } else {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(recent) { i in
                        Button { app.router.reveal(i.id); MainWindow.show(); close() } label: {
                            ObjectThumb(CardModel.cached(i), side: 66).overlay { if landed == i.id { StampLanding(diameter: 52) { Haptic.stamp.play() } } }
                        }
                        .buttonStyle(PressStyle()).help(i.displayTitle).accessibilityLabel(Text(i.displayTitle))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(Motion.settle, value: recent.map(\.id))
            }
            Divider()
            HStack {
                Button("Abrir Acervo") { MainWindow.show(); close() }.buttonStyle(.plain).foregroundStyle(Ink.accent).fontWeight(.medium)
                Spacer()
                Menu { Button("Redescobrir") { MainWindow.show(); app.router.sheet = .rediscover; close() }; Button("Ajustes…") { MainWindow.showSettings(); close() }; Divider(); Button("Encerrar o Acervo") { NSApp.terminate(nil) } } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(Text("Mais"))
            }
        }
        .padding(16)
        .frame(width: 350)
        .onChange(of: app.router.trayOpens, initial: true) { focused = true }
    }

    private func save() {
        guard text.nilIfBlank != nil else { return }
        app.save(text: text)
        text = ""
        land()
    }

    private func land() {
        landed = app.library.lastArrival?.id
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation(Motion.quick) { landed = nil } }
    }
}

// MARK: Global shortcut

/// Control Option A from any app. Carbon is still the only way that needs no permission.
final class HotKey {
    nonisolated(unsafe) private var reference: EventHotKeyRef?
    nonisolated(unsafe) private var handler: EventHandlerRef?
    private let action: () -> Void

    init?(_ action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return noErr }
            let me = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { me.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4143_5256, id: 1)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &reference) == noErr else { return nil }
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
#endif
