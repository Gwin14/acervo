import AcervoDesign
import AcervoKit
import SwiftUI
import UniformTypeIdentifiers

/// Sheet used when a file arrives from outside or from the menu.
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            TransferView()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 520, height: 560)
        #endif
    }
}

nonisolated struct RawDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    static let writableContentTypes: [UTType] = ExportFormat.allCases.map(\.contentType)
    var data: Data
    init(_ d: Data) { data = d }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension ExportFormat {
    nonisolated var contentType: UTType { UTType(filenameExtension: fileExtension) ?? .data }
}

struct TransferView: View {
    @Environment(AppModel.self) private var app
    @State private var picks = false
    @State private var progress: Double?
    @State private var result: Library.ImportResult?
    @State private var exporting: ExportFormat?
    @State private var document: RawDocument?

    var body: some View {
        Form {
            if let plan = app.pendingImport { planSection(plan) } else if let result { doneSection(result) }
            Section {
                Button("Escolher arquivo", systemImage: "square.and.arrow.down") { result = nil; picks = true }.disabled(progress != nil)
            } header: { Text("Importar") } footer: { Text("Aceita exportações do Raindrop.io, Pocket, Instapaper, mymind, Pinboard, Omnivore, favoritos do Safari, Chrome e Firefox, listas de feeds OPML e cópias do próprio Acervo.") }
            Section("Exportar") {
                ForEach(ExportFormat.allCases) { f in
                    Button { export(f) } label: {
                        VStack(alignment: .leading, spacing: 2) { Text(f.title).foregroundStyle(.primary); Text(f.detail).font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Importar e exportar")
        .inlineTitle()
        .fileImporter(isPresented: $picks, allowedContentTypes: [.html, .commaSeparatedText, .json, .xml, .plainText, UTType(filenameExtension: "opml") ?? .xml]) { r in
            if case .success(let url) = r {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { app.pendingImport = try Importer.read(try Data(contentsOf: url), fileName: url.lastPathComponent) } catch { app.show(Toast(text: error.localizedDescription)) }
            }
        }
        .fileExporter(isPresented: Binding { document != nil } set: { if !$0 { document = nil } }, document: document, contentType: exporting?.contentType ?? .json, defaultFilename: "Acervo \(Date.now.formatted(.iso8601.year().month().day()))") { r in
            if case .success = r { Haptic.success.play(); app.show(Toast(text: String(localized: "Exportado"))) }
            document = nil
        }
    }

    private func planSection(_ plan: ImportPlan) -> some View {
        Section {
            if plan.count > 0 { LabeledContent("Itens", value: plan.count.formatted()) }
            if plan.folderCount > 0 { LabeledContent("Coleções", value: plan.folderCount.formatted()) }
            if plan.feedCount > 0 { LabeledContent("Feeds", value: plan.feedCount.formatted()) }
            if let progress { ProgressView(value: progress).tint(Ink.accent) } else {
                Button("Importar tudo") { run(plan) }.fontWeight(.semibold)
                Button("Cancelar", role: .cancel) { app.pendingImport = nil }
            }
        } header: { Text("Pronto para importar") } footer: { Text("Links que você já tem não são duplicados. As capas chegam aos poucos, em segundo plano.") }
    }

    private func doneSection(_ r: Library.ImportResult) -> some View {
        Section {
            VStack(spacing: 14) {
                StampLanding(label: String(localized: "Importado"), diameter: 110) { Haptic.stamp.play() }
                Text(summary(r)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }

    private func summary(_ r: Library.ImportResult) -> String {
        if r.added == 0, r.feeds == 0, r.skipped > 0 { return String(localized: "Nada de novo: você já tinha tudo") }
        var parts = [String(localized: "\(r.added) itens novos")]
        if r.feeds > 0 { parts.append(String(localized: "\(r.feeds) feeds")) }
        if r.skipped > 0 { parts.append(String(localized: "\(r.skipped) que você já tinha")) }
        return parts.formatted(.list(type: .and))
    }

    private func run(_ plan: ImportPlan) {
        progress = 0
        Task {
            let r = await app.library.run(plan) { progress = $0 }
            withAnimation(Motion.settle) { progress = nil; app.pendingImport = nil; result = r }
        }
    }

    private func export(_ f: ExportFormat) {
        do {
            exporting = f
            document = RawDocument(try Exporter.export(f, items: app.library.allItems(), collections: app.library.collections(), feeds: app.library.feeds()))
        } catch { app.show(Toast(text: error.localizedDescription)) }
    }
}
