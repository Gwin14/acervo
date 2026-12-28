import Foundation

/// Every kind of thing a person can keep. The kind decides which physical
/// object represents the item in the library.
public enum ItemKind: String, Codable, CaseIterable, Sendable, Identifiable, Hashable {
    case music, podcast, book, video, movie, game, product, article, image, code, social, note, link

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .music: String(localized: "Música")
        case .podcast: String(localized: "Podcast")
        case .book: String(localized: "Livro")
        case .video: String(localized: "Vídeo")
        case .movie: String(localized: "Filme ou série")
        case .game: String(localized: "Jogo")
        case .product: String(localized: "Produto")
        case .article: String(localized: "Leitura")
        case .image: String(localized: "Imagem")
        case .code: String(localized: "Código")
        case .social: String(localized: "Post")
        case .note: String(localized: "Nota")
        case .link: String(localized: "Link")
        }
    }

    public var pluralTitle: String {
        switch self {
        case .music: String(localized: "Músicas")
        case .podcast: String(localized: "Podcasts")
        case .book: String(localized: "Livros")
        case .video: String(localized: "Vídeos")
        case .movie: String(localized: "Filmes e séries")
        case .game: String(localized: "Jogos")
        case .product: String(localized: "Produtos")
        case .article: String(localized: "Leituras")
        case .image: String(localized: "Imagens")
        case .code: String(localized: "Código")
        case .social: String(localized: "Posts")
        case .note: String(localized: "Notas")
        case .link: String(localized: "Links")
        }
    }

    public var symbol: String {
        switch self {
        case .music: "music.note"
        case .podcast: "mic"
        case .book: "book.closed"
        case .video: "play.rectangle"
        case .movie: "ticket"
        case .game: "gamecontroller"
        case .product: "tag"
        case .article: "newspaper"
        case .image: "photo"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .social: "bubble.left"
        case .note: "note.text"
        case .link: "link"
        }
    }

    /// The verb used by the primary action.
    public var openVerb: String {
        switch self {
        case .music, .podcast: String(localized: "Ouvir")
        case .video: String(localized: "Assistir")
        case .movie: String(localized: "Ver filme")
        case .book: String(localized: "Ver livro")
        case .article, .note: String(localized: "Ler")
        case .social: String(localized: "Ver post")
        case .game: String(localized: "Ver jogo")
        case .product: String(localized: "Ver produto")
        case .image: String(localized: "Ver imagem")
        case .code: String(localized: "Ver código")
        case .link: String(localized: "Abrir")
        }
    }

    /// Kinds whose objects already print the title on themselves.
    public var printsOwnTitle: Bool {
        switch self {
        case .movie, .podcast, .article, .code, .social, .note, .link: true
        case .music, .book, .video, .game, .product, .image: false
        }
    }
}
