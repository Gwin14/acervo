import AppIntents
import Foundation

/// Lets intents compiled into the widget reach the running app.
enum AppLink {
    @MainActor static var handler: ((URL) -> Void)?
    @MainActor static func open(_ string: String) { if let u = URL(string: string) { handler?(u) } }
}

struct PasteIntoLibraryIntent: AppIntent {
    static let title: LocalizedStringResource = "Guardar o que copiei"
    static let description = IntentDescription("Guarda o link, texto ou imagem que está na área de transferência.")
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult { AppLink.open("acervo://paste"); return .result() }
}

struct RediscoverIntent: AppIntent {
    static let title: LocalizedStringResource = "Redescobrir"
    static let description = IntentDescription("Traz de volta coisas que você guardou há um tempo.")
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult { AppLink.open("acervo://rediscover"); return .result() }
}

struct OpenLaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir Para depois"
    static let description = IntentDescription("Abre a fila do que você quer ver.")
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult { AppLink.open("acervo://later"); return .result() }
}
