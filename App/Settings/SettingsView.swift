import AcervoDesign
import AcervoKit
import SwiftUI

/// Sections shared by the iPhone and iPad sheet and the Mac settings window.
struct SyncSettings: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var sync = app.sync
        Section {
            Picker("Sincronização", selection: $sync.mode) {
                ForEach(SyncMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } header: { Text("iCloud") } footer: { Text(sync.mode.detail) }
        Section {
            Button { Task { await sync.syncNow() } } label: {
                HStack { Text("Sincronizar agora"); Spacer(); if sync.status == .syncing { ProgressView().controlSize(.small) } }
            }
            .disabled(sync.mode == .off || sync.status == .syncing)
        } footer: { Text(state) }
    }

    private var state: String {
        switch app.sync.status {
        case .off: String(localized: "Seus itens estão só neste aparelho.")
        case .unavailable(let why), .failed(let why): why
        case .syncing: String(localized: "Sincronizando")
        case .idle: app.sync.lastSync.map { String(localized: "Última vez \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "Ainda não sincronizou")
        }
    }
}

struct IntelligenceSettings: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var p = app.preferences
        Section {
            Toggle("Resumir o que eu guardo", isOn: $p.autoSummary)
            Toggle("Criar tags sozinho", isOn: $p.autoTags)
        } header: { Text("Inteligência") } footer: {
            Text(Intelligence.isReady ? "Tudo roda no aparelho com a Apple Intelligence. Nada do que você guarda é enviado." : "A Apple Intelligence não está ativa neste aparelho. As tags usam uma análise mais simples e os resumos vêm da própria página.")
        }
    }
}

struct AppearanceSettings: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var p = app.preferences
        Section("Aparência") {
            Picker("Tema", selection: $p.appearance) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }
            Picker("Biblioteca", selection: $p.layout) { Text("Objetos").tag(LibraryLayout.objects); Text("Lista").tag(LibraryLayout.list) }
            Picker("Tamanho dos objetos", selection: $p.density) { Text("Menor").tag(-1); Text("Padrão").tag(0); Text("Maior").tag(1) }
        }
        Section("Leitura") {
            Picker("Fonte", selection: $p.readerFace) { ForEach(ReaderFace.allCases) { Text($0.title).tag($0) } }
            Picker("Papel", selection: $p.readerPaper) { ForEach(ReaderPaper.allCases) { Text($0.title).tag($0) } }
            LabeledContent("Tamanho do texto") { Stepper(value: $p.readerSize, in: 14...34, step: 1) { Text("\(Int(p.readerSize))").monospacedDigit() } }
        }
    }
}

struct PrivacySettings: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var p = app.preferences
        Section {
            Toggle("Trancar com \(Biometrics.name)", isOn: Binding { p.locks } set: { on in Task { if await Biometrics.confirm() { p.locks = on } } })
            #if os(iOS)
            Toggle("Vibração", isOn: $p.haptics)
            #endif
        } footer: { Text("Com a tranca ligada, a biblioteca pede confirmação sempre que você volta ao app.") }
    }
}

struct StorageSettings: View {
    @Environment(AppModel.self) private var app
    @State private var bytes: (covers: Int, articles: Int, web: Int) = (0, 0, 0)

    var body: some View {
        Section {
            LabeledContent("Capas e imagens", value: size(bytes.covers))
            LabeledContent("Leituras offline", value: size(bytes.articles))
            LabeledContent("Imagens temporárias", value: size(bytes.web))
            Button("Limpar imagens temporárias") { RemoteImages.clearDisk(); measure(); Haptic.success.play() }.disabled(bytes.web == 0)
        } header: { Text("Espaço") } footer: { Text("Capas e leituras ficam no aparelho para abrir sem internet.") }
        .onAppear(perform: measure)
    }

    private func measure() { bytes = (CoverStore.bytes(in: AppGroup.covers), CoverStore.bytes(in: AppGroup.articles), RemoteImages.diskBytes) }
    private func size(_ n: Int) -> String { n.formatted(.byteCount(style: .file)) }
}

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ProSettings()
                Section {
                    NavigationLink { page("iCloud") { SyncSettings() } } label: { Label("iCloud", systemImage: "icloud") }
                    NavigationLink { page("Aparência e leitura") { AppearanceSettings() } } label: { Label("Aparência e leitura", systemImage: "textformat") }
                    NavigationLink { page("Inteligência") { IntelligenceSettings() } } label: { Label("Inteligência", systemImage: "text.bubble") }
                    NavigationLink { TransferView() } label: { Label("Importar e exportar", systemImage: "arrow.left.arrow.right") }
                }
                PrivacySettings()
                StorageSettings()
                AboutSettings()
                Section {
                    Button("Ver a apresentação de novo") { dismiss(); withAnimation(Motion.settle) { app.preferences.hasOnboarded = false } }
                    LabeledContent("Versão", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Ajustes")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark") { dismiss() } } }
        }
    }

    private func page(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        Form { content() }.formStyle(.grouped).navigationTitle(title).inlineTitle()
    }
}

#if os(macOS)
struct MacSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var p = app.preferences
        TabView {
            Tab("Geral", systemImage: "gearshape") {
                Form {
                    ProSettings()
                    Section {
                        Toggle("Mostrar na barra de menus", isOn: $p.showsMenuBar)
                        Toggle("Atalho global", isOn: $p.usesHotKey)
                    } footer: { Text("Control Option A abre o painel de guardar de qualquer app. Você também pode arrastar links até o ícone.") }
                    PrivacySettings()
                    Section { Button("Ver a apresentação de novo") { withAnimation(Motion.settle) { p.hasOnboarded = false }; MainWindow.show() } }
                    AboutSettings()
                }
                .formStyle(.grouped)
            }
            Tab("Aparência", systemImage: "textformat") { Form { AppearanceSettings() }.formStyle(.grouped) }
            Tab("iCloud", systemImage: "icloud") { Form { SyncSettings() }.formStyle(.grouped) }
            Tab("Inteligência", systemImage: "text.bubble") { Form { IntelligenceSettings() }.formStyle(.grouped) }
            Tab("Dados", systemImage: "externaldrive") { TransferView() }
        }
        .frame(width: 520, height: 460)
    }
}
#endif
