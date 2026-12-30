import AcervoDesign
import AcervoKit
import Foundation

/// Drawn pieces for screens that need something on the desk before anything was saved.
enum Samples {
    /// Language the app is showing, such as "pt" or "de".
    static let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"

    static let cards: [CardModel] = [
        CardModel(id: id(1), kind: .article, title: String(localized: "A cidade que guardava todos os livros do mundo"), subtitle: String(localized: "Revista"), excerpt: String(localized: "Navios que paravam no porto deixavam seus rolos para cópia."), palette: [HexColor("#E8E6DF")!]),
        CardModel(id: id(2), kind: .movie, title: String(localized: "Noite Americana"), subtitle: "1973", palette: [HexColor("#24506B")!, HexColor("#E3C16F")!]),
        book,
        CardModel(id: id(4), kind: .note, title: "", body: String(localized: "Comprar tinta para a sala. Testar o verde antes.")),
        CardModel(id: id(5), kind: .music, title: "Samba Esquema Novo", subtitle: "Jorge Ben", palette: [HexColor("#D9932F")!, HexColor("#E9E3D0")!]),
    ]
    static let book = CardModel(id: id(3), kind: .book, title: String(localized: "Grande Sertão"), subtitle: String(localized: "Guimarães Rosa"), palette: [HexColor("#A6452F")!, HexColor("#F0D9A8")!])

    /// The same article in the person's Wikipedia.
    static var alexandria: String {
        switch language {
        case "pt": "https://pt.wikipedia.org/wiki/Biblioteca_de_Alexandria"
        case "es": "https://es.wikipedia.org/wiki/Biblioteca_de_Alejandr%C3%ADa"
        case "fr": "https://fr.wikipedia.org/wiki/Biblioth%C3%A8que_d%27Alexandrie"
        case "de": "https://de.wikipedia.org/wiki/Bibliothek_von_Alexandria"
        case "it": "https://it.wikipedia.org/wiki/Biblioteca_di_Alessandria"
        default: "https://en.wikipedia.org/wiki/Library_of_Alexandria"
        }
    }

    private static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000010\(n)")! }
}
