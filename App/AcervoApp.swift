import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

@main
struct AcervoApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(PhoneDelegate.self) private var delegate
    #else
    @NSApplicationDelegateAdaptor(MacDelegate.self) private var delegate
    #endif
    @State private var app = AppModel.shared

    init() {
        AppLink.handler = { AppModel.shared.handle($0) }
        Shortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        #if os(macOS)
        Window("Acervo", id: "main") {
            RootView()
                .environment(app)
                .modelContainer(app.library.container)
                .frame(minWidth: 720, minHeight: 480)
                .modifier(OpensMainWindow())
        }
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        .commands { AppCommands(app: app) }

        Settings {
            MacSettings()
                .environment(app)
                .modelContainer(app.library.container)
                .tint(Ink.accent)
        }
        #else
        WindowGroup {
            RootView()
                .environment(app)
                .modelContainer(app.library.container)
        }
        .commands { AppCommands(app: app) }
        .backgroundTask(.appRefresh(PhoneDelegate.refreshID)) { await PhoneDelegate.refresh() }
        #endif
    }
}

/// Menu bar on the Mac, held-⌘ shortcuts on the iPad.
struct AppCommands: Commands {
    let app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Adicionar…") { app.router.sheet = .add(text: nil) }.keyboardShortcut("n")
            Button("Guardar o que copiei") { app.pasteIntoLibrary() }.keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button("Nova coleção…") { app.router.sheet = .editCollection(nil) }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Nova coleção inteligente…") { app.router.sheet = .editSmart(nil) }.keyboardShortcut("n", modifiers: [.command, .option])
            Button("Seguir um feed…") { app.router.sheet = .addFeed }.keyboardShortcut("l", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .importExport) {
            Button("Importar e exportar…") { app.pendingImport = nil; app.router.sheet = .importer }.keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("Ir") {
            Button("Biblioteca") { go(.scope(.all), .library) }.keyboardShortcut("1")
            Button("Feeds") { go(.feeds, .feeds) }.keyboardShortcut("2")
            Button("Coleções") { go(.collections, .collections) }.keyboardShortcut("3")
            Button("Buscar") { go(.search, .search) }.keyboardShortcut("f")
            Button("Catálogos") { app.router.openCatalog() }.keyboardShortcut("4")
            Divider()
            Button("Voltar") { app.router.pop() }.keyboardShortcut("[")
            Divider()
            Button("Redescobrir") { app.router.sheet = .rediscover }.keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Perguntar ao acervo") { app.router.sheet = .ask(nil) }.keyboardShortcut("j")
            Button("Carteirinha") { app.router.sheet = .libraryCard }
        }
        CommandGroup(after: .sidebar) {
            Button("Objetos maiores") { step(1) }.keyboardShortcut("+")
            Button("Objetos menores") { step(-1) }.keyboardShortcut("-")
            Divider()
            Button("Sincronizar agora") { Task { await app.sync.syncNow() } }.keyboardShortcut("s", modifiers: [.command, .option]).disabled(app.sync.mode == .off)
        }
    }

    private func go(_ place: Place, _ tab: AppTab) {
        if app.router.isCompact { app.router.tab = tab } else { app.router.place = place }
    }

    private func step(_ d: Int) { withAnimation(Motion.settle) { app.preferences.density = min(1, max(-1, app.preferences.density + d)) } }
}
