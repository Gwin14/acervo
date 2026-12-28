import AcervoKit
import AppIntents
import Foundation

struct ItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Item do Acervo"
    static let defaultQuery = ItemEntityQuery()

    let id: UUID
    @Property(title: "Título") var title: String
    @Property(title: "Tipo") var kind: String
    @Property(title: "Link") var url: URL?
    @Property(title: "Resumo") var summary: String

    @MainActor init(_ item: Item) {
        id = item.id
        title = item.displayTitle
        kind = item.kind.title
        url = item.url
        summary = item.summary.nilIfBlank ?? item.excerpt
        thumbnail = CoverStore.exists(item.id) ? CoverStore.url(for: item.id) : nil
    }

    private var thumbnail: URL?
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(kind)", image: thumbnail.map { .init(url: $0) })
    }
}

struct ItemEntityQuery: EntityStringQuery {
    @MainActor func entities(for ids: [UUID]) async throws -> [ItemEntity] { ids.compactMap { AppModel.shared.library.item($0) }.map(ItemEntity.init) }
    @MainActor func entities(matching text: String) async throws -> [ItemEntity] { AppModel.shared.library.search(text, limit: 20).map(ItemEntity.init) }
    @MainActor func suggestedEntities() async throws -> [ItemEntity] { AppModel.shared.library.allItems().prefix(12).map(ItemEntity.init) }
}

struct SaveLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Guardar link"
    static let description = IntentDescription("Guarda um link e deixa o Acervo descobrir o que é.")

    @Parameter(title: "Link") var url: URL
    @Parameter(title: "Para depois", default: false) var isLater: Bool

    static var parameterSummary: some ParameterSummary { Summary("Guardar \(\.$url) no Acervo") { \.$isLater } }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<ItemEntity> & ProvidesDialog {
        guard let item = AppModel.shared.save(Capture(url: url, isLater: isLater)) else { throw IntentFailure.empty }
        return .result(value: ItemEntity(item), dialog: "Guardado em \(item.kind.pluralTitle)")
    }
}

struct SaveNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Guardar nota"
    static let description = IntentDescription("Guarda um texto como nota.")

    @Parameter(title: "Texto", inputOptions: String.IntentInputOptions(multiline: true)) var text: String

    static var parameterSummary: some ParameterSummary { Summary("Guardar a nota \(\.$text)") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<ItemEntity> & ProvidesDialog {
        guard let item = AppModel.shared.save(Capture.from(text: text)) else { throw IntentFailure.empty }
        return .result(value: ItemEntity(item), dialog: "Guardado em \(item.kind.pluralTitle)")
    }
}

struct FindItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Buscar no Acervo"
    static let description = IntentDescription("Encontra itens por título, tag, cor ou texto.")

    @Parameter(title: "Busca") var query: String

    static var parameterSummary: some ParameterSummary { Summary("Buscar \(\.$query) no Acervo") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[ItemEntity]> {
        .result(value: AppModel.shared.library.search(query, limit: 25).map(ItemEntity.init))
    }
}

struct OpenItemIntent: OpenIntent {
    static let title: LocalizedStringResource = "Abrir item"
    @Parameter(title: "Item") var target: ItemEntity
    @MainActor func perform() async throws -> some IntentResult { AppModel.shared.router.reveal(target.id); return .result() }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case empty
    var localizedStringResource: LocalizedStringResource { "Não havia nada para guardar." }
}

struct Shortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .teal
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PasteIntoLibraryIntent(), phrases: ["Guardar no \(.applicationName)", "Guardar o que copiei no \(.applicationName)"], shortTitle: "Guardar cópia", systemImageName: "doc.on.clipboard")
        AppShortcut(intent: SaveNoteIntent(), phrases: ["Nova nota no \(.applicationName)", "Anotar no \(.applicationName)"], shortTitle: "Nova nota", systemImageName: "note.text")
        AppShortcut(intent: RediscoverIntent(), phrases: ["Redescobrir no \(.applicationName)"], shortTitle: "Redescobrir", systemImageName: "arrow.counterclockwise")
        AppShortcut(intent: OpenLaterIntent(), phrases: ["O que tenho para depois no \(.applicationName)"], shortTitle: "Para depois", systemImageName: "clock")
    }
}
