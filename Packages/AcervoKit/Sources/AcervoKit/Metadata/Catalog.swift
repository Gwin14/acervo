import Foundation

/// Public catalogs a person can search without leaving the app. None of them needs an account or a key.
public enum Catalog: String, CaseIterable, Identifiable, Codable, Sendable {
    case music, books, movies, series, games, podcasts, articles, code
    public var id: String { rawValue }

    public var kind: ItemKind {
        switch self {
        case .music: .music
        case .books: .book
        case .movies, .series: .movie
        case .games: .game
        case .podcasts: .podcast
        case .articles: .article
        case .code: .code
        }
    }

    public var title: String {
        switch self {
        case .movies: String(localized: "Filmes")
        case .series: String(localized: "Séries")
        case .articles: String(localized: "Wikipédia")
        default: kind.pluralTitle
        }
    }

    /// Who keeps the catalog, credited under the results.
    public var source: (name: String, url: URL) {
        switch self {
        case .music: ("Apple Music", URL(string: "https://music.apple.com")!)
        case .books: ("Apple Books", URL(string: "https://books.apple.com")!)
        case .podcasts: ("Apple Podcasts", URL(string: "https://podcasts.apple.com")!)
        case .movies, .articles: (String(localized: "Wikipédia"), URL(string: "https://www.wikipedia.org")!)
        case .series: ("TVmaze", URL(string: "https://www.tvmaze.com")!)
        case .games: (String(localized: "Steam e Wikipédia"), URL(string: "https://store.steampowered.com")!)
        case .code: ("GitHub", URL(string: "https://github.com")!)
        }
    }

    public var symbol: String { self == .series ? "tv" : kind.symbol }

    /// The catalog that shelves a kind, when there is one.
    public init?(kind: ItemKind) {
        guard let c = Self.allCases.first(where: { $0.kind == kind }) else { return nil }
        self = c
    }
}

public struct CatalogEntry: Identifiable, Hashable, Sendable {
    /// Same address, same id, so a cover drawn once is never fetched twice.
    public let id: UUID
    public let catalog: Catalog
    public var found: LinkMetadata
    /// Lighter covers for the grid, tried in order.
    public var previews: [URL]
    /// "Álbum, 1972"
    public var detail: String?
    /// Other names it answers to, like the original title of a film.
    var names: [String] = []
    /// Its number in Wikidata, where the name in each country is kept.
    var fact: String?
    /// How many people looked it up lately. Settles ties.
    var visits = 0

    public init(_ catalog: Catalog, _ found: LinkMetadata, previews: [URL?] = [], detail: String? = nil) {
        self.catalog = catalog
        self.found = found
        self.previews = (previews + [found.coverURL]).compactMap(\.self)
        self.detail = detail?.nilIfBlank
        id = Self.stableID(URLNormalizer.key(for: found.url))
    }

    public var title: String { found.title ?? "" }

    static func stableID(_ s: String) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 { s.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } }
        let a = fnv(0xcbf2_9ce4_8422_2325).bigEndian, b = fnv(0x8422_2325_cbf2_9ce4).bigEndian
        return withUnsafeBytes(of: (a, b)) { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) as UUID }
    }

    /// Two shops sell the same record: title and author tell they are one thing.
    var shelfKeys: [String] { [URLNormalizer.key(for: found.url)] + Self.titleKeys(kind: catalog.kind, title: title, subtitle: found.subtitle ?? "", meta: found.meta) }

    static func titleKeys(kind: ItemKind, title: String, subtitle: String, meta: ItemMeta) -> [String] {
        let t = plain(title)
        guard !t.isEmpty else { return [] }
        switch kind {
        case .movie: return meta.year.map { ["\(kind.rawValue)|\(t)|\($0)"] } ?? []
        case .game: return ["\(kind.rawValue)|\(t)"]
        case .music:
            // A song often shares its name with the album, and a live take with the studio one.
            guard let who = plain(subtitle).split(separator: " ").first else { return [] }
            return ["\(kind.rawValue)|\(title.folded.trimmingCharacters(in: .whitespaces))|\(who)|\((meta.trackCount ?? 1) > 1)"]
        case .book, .podcast:
            guard let who = plain(subtitle).split(separator: " ").first else { return [] }
            return ["\(kind.rawValue)|\(t)|\(who)"]
        default: return []
        }
    }

    static func plain(_ s: String) -> String {
        s.folded.replacing(/\s*[\(\[].*$/, with: "").split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

/// Where a language keeps its films, games and series. English is the fallback of all of them.
struct CatalogLanguage: Sendable {
    let code, steam: String
    var film = "Infobox film", game = "Infobox video game", series = ""

    static let english = CatalogLanguage(code: "en", steam: "english")
    static let all: [CatalogLanguage] = [
        .init(code: "pt", steam: "brazilian", film: "Info/Filme", game: "Info/Jogo eletrônico", series: "Info/Televisão"),
        .init(code: "es", steam: "spanish", film: "Ficha de película", game: "Ficha de videojuego", series: "Ficha de serie de televisión"),
        .init(code: "fr", steam: "french", film: "Infobox Cinéma (film)", game: "Infobox Jeu vidéo", series: "Infobox Série télévisée"),
        .init(code: "de", steam: "german", film: "Infobox Film", game: "Infobox Computer- und Videospiel", series: "Infobox Fernsehsendung"),
        .init(code: "it", steam: "italian", film: "Film", game: "Videogioco", series: "FictionTV"),
        english,
    ]
    static func of(_ code: String?) -> CatalogLanguage { all.first { $0.code == code?.prefix(2).lowercased() } ?? english }
    static var current: CatalogLanguage { of(Locale.preferredLanguages.first) }
    var isEnglish: Bool { code == "en" }
}

public struct CatalogSearch: Sendable {
    public static let shared = CatalogSearch()
    let http: HTTPClient
    let region: String
    let language: CatalogLanguage

    public init(http: HTTPClient = .shared, region: String? = nil, language: String? = nil) {
        self.http = http
        self.region = (region ?? Locale.current.region?.identifier ?? "US").uppercased()
        self.language = language.map(CatalogLanguage.of) ?? .current
    }

    // MARK: Search

    public func search(_ term: String, in catalog: Catalog) async throws -> [CatalogEntry] {
        guard let term = term.nilIfBlank else { return [] }
        switch catalog {
        case .music:
            return try await merged(term, [{ try await apple(term, "album", .music) }, { try await apple(term, "song", .music) }])
        case .books: return try await apple(term, "ebook", .books)
        case .podcasts: return try await apple(term, "podcast", .podcasts)
        case .movies:
            return try await merged(term, [{ try await encyclopedia(term, .movies) }])
        case .series:
            async let local = language.isEnglish ? [] : (try? await wiki(term, .series, language.code, language.series)) ?? []
            let found = Self.shows(try await data(Self.query("https://api.tvmaze.com/search/shows", ["q": term])))
            let known = await local
            return Self.rank([found.map { Self.translated($0, by: known) }], for: term)
        case .games:
            let steam = Self.query("https://store.steampowered.com/api/storesearch/", ["term": term, "l": language.steam, "cc": region])
            return try await merged(term, [{ Self.steamResults(try await data(steam)) }, { try await encyclopedia(term, .games) }])
        case .articles: return try await wiki(term, .articles, language.code, nil)
        case .code: return Self.repositories(try await data(Self.query("https://api.github.com/search/repositories", ["q": term, "per_page": "24"])))
        }
    }

    // MARK: Before typing

    /// What people are looking at today, so the screen never opens empty.
    public func chart(_ catalog: Catalog) async throws -> [CatalogEntry] {
        let cc = region.lowercased()
        switch catalog {
        case .music: return Self.marketing(try await local { "https://rss.applemarketingtools.com/api/v2/\($0)/music/most-played/24/albums.json" }, .music)
        case .podcasts: return Self.marketing(try await local { "https://rss.applemarketingtools.com/api/v2/\($0)/podcasts/top/24/podcasts.json" }, .podcasts)
        case .books: return Self.storeFeed(try await local { "https://itunes.apple.com/\($0)/rss/toppaidebooks/limit=24/json" }, .books)
        case .movies: return Self.storeFeed(try await local { "https://itunes.apple.com/\($0)/rss/topmovies/limit=24/json" }, .movies)
        case .series:
            return Array(Self.shows(try await data(URL(string: "https://api.tvmaze.com/shows?page=0")!)).sorted { ($0.found.meta.rating ?? 0) > ($1.found.meta.rating ?? 0) }.prefix(24))
        case .games: return Self.steamSellers(try await data(URL(string: "https://store.steampowered.com/api/featuredcategories?cc=\(cc)&l=\(language.steam)")!))
        case .articles:
            // Today's list is only ready in the evening, the one from two days ago always is.
            let day = Date.now.addingTimeInterval(-2 * 86_400).formatted(.verbatim("\(year: .defaultDigits)/\(month: .twoDigits)/\(day: .twoDigits)", locale: .init(identifier: "en_US_POSIX"), timeZone: .gmt, calendar: .init(identifier: .gregorian)))
            return Self.mostRead(try await data(URL(string: "https://\(language.code).wikipedia.org/api/rest_v1/feed/featured/\(day)")!))
        case .code:
            let since = Date.now.addingTimeInterval(-365 * 86_400).formatted(.iso8601.year().month().day())
            return Self.repositories(try await data(Self.query("https://api.github.com/search/repositories", ["q": "created:>\(since)", "sort": "stars", "order": "desc", "per_page": "24"])))
        }
    }

    // MARK: Details

    /// Films, series and console games live at addresses that read as plain articles. This keeps them what they are.
    public func details(of url: URL, kind: ItemKind) async -> LinkMetadata? {
        let host = URLNormalizer.displayHost(url)
        if host.hasSuffix("wikipedia.org"), kind == .movie || kind == .game { return try? await wikiDetails(url, kind) }
        guard kind == .movie else { return nil }
        if host == "tvmaze.com", let id = url.pathComponents.first(where: { Int($0) != nil }) { return try? await showDetails(id) }
        if host == "itunes.apple.com", let id = url.lastPathComponent.firstMatch(of: /id(\d+)/)?.1 {
            guard let r = try? await ITunes.lookup(id: String(id), country: region, http: http).first else { return nil }
            return Self.entry(r, .movies)?.found
        }
        return nil
    }

    private func wikiDetails(_ url: URL, _ kind: ItemKind) async throws -> LinkMetadata? {
        guard let lang = url.host()?.split(separator: ".").first, let slug = url.path().components(separatedBy: "/wiki/").last?.removingPercentEncoding else { return nil }
        let q = Self.query("https://\(lang).wikipedia.org/w/api.php", Self.wikiFields.merging(["titles": slug, "redirects": "1"]) { $1 })
        guard let page = Self.wikiPages(try await data(q)).first else { return nil }
        let entry = page.entry(kind == .game ? .games : .movies, in: region)
        var out = (!language.isEnglish && kind == .movie ? await named([entry]).first ?? entry : entry).found
        if let id = page.pageprops?.wikibase_item { await fill(&out, wikidata: id, lang: String(lang)) }
        return out
    }

    private func showDetails(_ id: String) async throws -> LinkMetadata? {
        guard let show = Self.show(try await data(URL(string: "https://api.tvmaze.com/shows/\(id)?embed=cast")!)) else { return nil }
        guard !language.isEnglish, let known = try? await wiki(show.title, .series, language.code, language.series) else { return show.found }
        return Self.translated(show, by: known).found
    }

    /// A series keeps its poster and gains the name and the text people know here.
    static func translated(_ show: CatalogEntry, by known: [CatalogEntry]) -> CatalogEntry {
        let name = CatalogEntry.plain(show.title)
        guard let same = known.first(where: { k in
            let years = [k.found.meta.year, show.found.meta.year].compactMap(\.self)
            return ([k.title] + k.names).contains { CatalogEntry.plain($0) == name } && (years.count < 2 || abs(years[0] - years[1]) <= 1)
        }) else { return show }
        var out = show
        out.names = [show.title] + same.names
        out.found.title = same.title
        if let e = same.found.excerpt { out.found.excerpt = e }
        return out
    }

    /// Asks for the name of every film in this country at once.
    private func named(_ films: [CatalogEntry], asked: String = "") async -> [CatalogEntry] {
        struct Root: Decodable { var entities: [String: E]; struct E: Decodable { var labels: [String: L]?; var aliases: [String: [L]]? }; struct L: Decodable { var value: String } }
        let missing = films.filter { $0.names.count < 2 }.compactMap(\.fact)
        let lang = language.code == "pt" && region != "PT" ? "pt-br" : language.code
        guard !missing.isEmpty, let d = try? await data(Self.query("https://www.wikidata.org/w/api.php", ["action": "wbgetentities", "ids": missing.joined(separator: "|"), "props": "labels|aliases", "languages": lang, "format": "json"])),
              let names = try? JSONDecoder().decode(Root.self, from: d).entities else { return films }
        return films.map { f in
            guard f.names.count < 2, let e = f.fact.flatMap({ names[$0] }) else { return f }
            let words = CatalogEntry.plain(asked).split(separator: " "), others = (e.aliases?[lang] ?? []).map(\.value)
            // An alias becomes the title only when it is what the person typed.
            guard let label = (e.labels?[lang]?.value ?? others.first { a in !words.isEmpty && words.allSatisfy(CatalogEntry.plain(a).contains) })?.replacing(/\s*\([^)]*\)$/, with: "").nilIfBlank else { return f }
            var out = f
            out.names.append(f.title)
            out.found.title = label
            return out
        }
    }

    /// Runtime, director and cast come from Wikidata, which keeps them as facts instead of prose.
    private func fill(_ out: inout LinkMetadata, wikidata id: String, lang: String) async {
        struct Entities: Decodable { var entities: [String: Entity] }
        struct Entity: Decodable { var claims: [String: [Claim]]?; var labels: [String: Label]? }
        struct Label: Decodable { var value: String }
        struct Claim: Decodable {
            var amount: String?
            var ref: String?
            enum K: String, CodingKey { case mainsnak, datavalue, value, amount, id }
            init(from d: any Decoder) throws {
                let v = try? d.container(keyedBy: K.self).nestedContainer(keyedBy: K.self, forKey: .mainsnak).nestedContainer(keyedBy: K.self, forKey: .datavalue).nestedContainer(keyedBy: K.self, forKey: .value)
                amount = try? v?.decode(String.self, forKey: .amount)
                ref = try? v?.decode(String.self, forKey: .id)
            }
        }
        let base = "https://www.wikidata.org/w/api.php"
        guard let d = try? await data(Self.query(base, ["action": "wbgetentities", "ids": id, "props": "claims", "format": "json"])),
              let claims = try? JSONDecoder().decode(Entities.self, from: d).entities[id]?.claims else { return }
        if let m = claims["P2047"]?.first?.amount.flatMap(Double.init), m < 1_000 { out.meta.durationSeconds = Int(m) * 60 }
        let people = ["P57": 2, "P161": 5, "P178": 1, "P400": 4]
        let refs = people.mapValues { _ in [String]() }.merging(people.map { k, n in (k, (claims[k] ?? []).prefix(n).compactMap(\.ref)) }) { $1 }
        let ids = refs.values.flatMap(\.self)
        guard !ids.isEmpty, let l = try? await data(Self.query(base, ["action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": "labels", "languages": "\(lang)|en|mul", "format": "json"])),
              let names = try? JSONDecoder().decode(Entities.self, from: l).entities else { return }
        func labels(_ p: String) -> [String] { (refs[p] ?? []).compactMap { names[$0]?.labels.flatMap { ($0[lang] ?? $0["mul"] ?? $0["en"])?.value } } }
        if out.kind == .game {
            out.subtitle = labels("P178").first ?? out.subtitle
            out.meta.platform = labels("P400").joined(separator: ", ").nilIfBlank
        } else {
            out.meta.director = labels("P57").joined(separator: ", ").nilIfBlank ?? out.meta.director
            out.meta.cast = labels("P161").isEmpty ? nil : labels("P161")
            out.subtitle = out.meta.director ?? out.subtitle
        }
    }

    // MARK: Asking

    private func data(_ url: URL) async throws -> Data {
        // Wikimedia asks programs to say who they are instead of dressing up as a browser.
        let isWiki = url.host()?.contains("wiki") == true
        let r = try await http.get(url, accept: "application/json", headers: isWiki ? ["User-Agent": "Acervo/1.0 (bookmarking app for iPhone, iPad and Mac)"] : [:])
        guard (200..<300).contains(r.status) else { throw HTTPError.status(r.status) }
        return r.data
    }

    /// Small countries have no chart of their own.
    private func local(_ address: (String) -> String) async throws -> Data {
        do { return try await data(URL(string: address(region.lowercased()))!) } catch HTTPError.status { return try await data(URL(string: address("us"))!) }
    }

    private func apple(_ term: String, _ entity: String, _ c: Catalog) async throws -> [CatalogEntry] {
        try await ITunes.search(term, entity: entity, http: http, limit: c == .music ? 15 : 24, country: region).compactMap { Self.entry($0, c) }
    }

    /// The person's own language first. English only fills in when that one knows too little.
    private func encyclopedia(_ term: String, _ c: Catalog) async throws -> [CatalogEntry] {
        let en = c == .games ? CatalogLanguage.english.game : CatalogLanguage.english.film
        guard !language.isEnglish else { return try await wiki(term, c, "en", en) }
        let own = try await wiki(term, c, language.code, c == .games ? language.game : language.film), known = own.count { Self.score($0, for: term) >= 10 }
        async let more = known < 3 ? (try? await wiki(term, c, "en", en)) ?? [] : []
        async let here = c == .movies ? await named(own, asked: term) : own
        return await here + more
    }

    private func wiki(_ term: String, _ c: Catalog, _ lang: String, _ template: String?) async throws -> [CatalogEntry] {
        // The last word may still be half typed.
        let clean = term.replacing("\"", with: " ").replacing(/[*:~]/, with: " ").trimmingCharacters(in: .whitespaces)
        let open = clean.last?.isLetter == true && (clean.split(separator: " ").last?.count ?? 0) > 2 ? clean + "*" : clean
        // Counting visits takes the longest, so only the list with many near ties asks for it.
        var fields = Self.wikiFields
        if lang == "en" || c == .series || c == .articles { fields["prop"] = fields["prop"]?.replacing("|pageviews", with: ""); fields["pvipdays"] = nil }
        let q = Self.query("https://\(lang).wikipedia.org/w/api.php", fields.merging(["generator": "search", "gsrlimit": "20", "gsrsearch": open + (template.map { " hastemplate:\"\($0)\"" } ?? "")]) { $1 })
        return Self.wikiPages(try await data(q)).map { $0.entry(c, in: region) }
    }

    /// Asks every source at once. One being down is not an error while another answers.
    private func merged(_ term: String, _ sources: [@Sendable () async throws -> [CatalogEntry]]) async throws -> [CatalogEntry] {
        let answers = await withTaskGroup(of: (Int, Result<[CatalogEntry], any Error>).self) { group in
            for (i, s) in sources.enumerated() { group.addTask { do { return (i, .success(try await s())) } catch { return (i, .failure(error)) } } }
            return await group.reduce(into: [(Int, Result<[CatalogEntry], any Error>)]()) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let lists = answers.compactMap { try? $0.get() }
        if lists.isEmpty, case .failure(let e)? = answers.first { throw e }
        return Self.rank(lists, for: term)
    }

    // MARK: Ordering

    static func score(_ e: CatalogEntry, for term: String) -> Int {
        let wanted = CatalogEntry.plain(term), words = wanted.split(separator: " ").map(String.init), t = CatalogEntry.plain(e.title)
        let called = [t] + e.names.map(CatalogEntry.plain)
        let about = [t, e.found.subtitle ?? "", e.detail ?? "", String((e.found.excerpt ?? "").prefix(320))].joined(separator: " ").folded
        let base = called.contains(wanted) ? 40 : called.contains { n in words.allSatisfy(n.contains) } ? 20 : words.allSatisfy(about.contains) ? 12 : 0
        return base + (e.previews.isEmpty ? 0 : 5)
    }

    static func rank(_ lists: [[CatalogEntry]], for term: String) -> [CatalogEntry] {
        var seen: Set<String> = [], out: [(entry: CatalogEntry, score: Int, place: Int)] = []
        for (l, list) in lists.enumerated() {
            for (i, e) in list.enumerated() {
                let same = e.catalog == .games ? "" : "\(e.found.meta.year ?? 0)|\(e.found.meta.trackCount ?? 0)|\((e.found.subtitle ?? "").folded)"
                let keys = [URLNormalizer.key(for: e.found.url), "\(CatalogEntry.plain(e.title))|\(same)"] + (e.fact.map { [$0] } ?? [])
                guard keys.allSatisfy({ !seen.contains($0) }) else { continue }
                seen.formUnion(keys)
                // The first answers of a source found something for a reason, even without the words in sight.
                out.append((e, max(score(e, for: term), i < 3 ? 11 : 0), i * lists.count + l))
            }
        }
        let good = out.filter { $0.score >= 10 }
        return (good.isEmpty ? out : good).sorted { ($0.score, $0.entry.visits, -$0.place) > ($1.score, $1.entry.visits, -$1.place) }.map(\.entry)
    }

    static func query(_ base: String, _ items: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacing("+", with: "%2B")
        return c.url!
    }
}

// MARK: - Reading the answers

extension CatalogSearch {
    static func apple(_ s: String?, _ side: Int) -> URL? {
        s.flatMap { URL(string: $0.replacing(/\/\d+x\d+(?:bb|cc|sr)?(?:-\d+)?\.\w+$/, with: "/\(side)x\(side)bb.jpg")) }
    }

    static func entry(_ r: ITunesResult, _ c: Catalog) -> CatalogEntry? {
        let isSong = r.wrapperType == "track" && c == .music
        guard let title = (isSong || c != .music ? r.trackName : nil) ?? r.collectionName ?? r.trackName,
              let url = ((isSong || c != .music ? r.trackViewUrl : nil) ?? r.collectionViewUrl ?? r.trackViewUrl).flatMap(URL.init(string:)) else { return nil }
        var f = LinkMetadata(url: URLNormalizer.clean(url))
        f.kind = c.kind
        f.title = title
        f.subtitle = r.artistName
        f.excerpt = (r.longDescription ?? r.description).map { HTMLParser.parse($0).innerText.truncated(to: 600) }
        let art = r.artworkUrl600 ?? r.artworkUrl512 ?? r.artworkUrl100
        f.coverURL = apple(art, 1200)
        f.meta.genres = r.primaryGenreName.map { [$0] } ?? r.genres.map { Array($0.prefix(3)) }
        if let v = r.averageUserRating { f.meta.rating = v; f.meta.ratingScale = 5 }
        var detail: String?
        switch c {
        case .music:
            f.siteName = "Apple Music"
            f.coverAspect = 1
            f.meta.year = r.year
            f.meta.audioURL = r.previewUrl
            f.meta.audioIsPreview = r.previewUrl != nil ? true : nil
            f.meta.durationSeconds = r.trackTimeMillis.map { $0 / 1000 }
            if !isSong { f.meta.trackCount = r.trackCount }
            let what = isSong ? String(localized: "Música") : String(localized: "Álbum")
            detail = r.year.map { "\(what), \($0)" } ?? what
        case .podcasts:
            f.siteName = "Apple Podcasts"
            f.coverAspect = 1
            f.meta.feedURLs = r.feedUrl.map { [$0] }
        case .movies:
            f.siteName = "Apple TV"
            f.meta.year = r.year
            f.meta.director = r.artistName
            f.meta.durationSeconds = r.trackTimeMillis.map { $0 / 1000 }
            detail = r.year.map(String.init)
        default:
            f.siteName = "Apple Books"
            f.meta.year = r.year
            f.meta.price = r.formattedPrice
            detail = r.year.map(String.init)
        }
        return CatalogEntry(c, f, previews: [apple(art, 500)], detail: detail)
    }

    static func marketing(_ data: Data, _ c: Catalog) -> [CatalogEntry] {
        struct Root: Decodable { var feed: Feed; struct Feed: Decodable { var results: [Row] } }
        struct Row: Decodable { var artistName: String?; var name: String; var releaseDate: String?; var artworkUrl100: String?; var url: String?; var genres: [Genre]?; struct Genre: Decodable { var name: String } }
        return ((try? JSONDecoder().decode(Root.self, from: data))?.feed.results ?? []).compactMap { r in
            guard let url = r.url.flatMap(URL.init(string:)) else { return nil }
            var f = LinkMetadata(url: URLNormalizer.clean(url))
            f.kind = c.kind
            f.title = r.name
            f.subtitle = r.artistName
            f.coverURL = apple(r.artworkUrl100, 1200)
            f.coverAspect = 1
            f.siteName = c == .music ? "Apple Music" : "Apple Podcasts"
            f.meta.genres = r.genres?.first.map { [$0.name] }
            if c == .music { f.meta.year = r.releaseDate.flatMap { Int($0.prefix(4)) } }
            return CatalogEntry(c, f, previews: [apple(r.artworkUrl100, 500)], detail: f.meta.year.map(String.init))
        }
    }

    /// The old store feeds wrap every value in a "label" and send one link or a list of them.
    static func storeFeed(_ data: Data, _ c: Catalog) -> [CatalogEntry] {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let rows = (root?["feed"] as? [String: Any])?["entry"] as? [[String: Any]] ?? []
        return rows.compactMap { r in
            func label(_ k: String) -> String? { (r[k] as? [String: Any])?["label"] as? String }
            guard let title = label("im:name"), let url = label("id").flatMap(URL.init(string:)) else { return nil }
            let art = (r["im:image"] as? [[String: Any]])?.last?["label"] as? String
            var f = LinkMetadata(url: URLNormalizer.clean(url))
            f.kind = c.kind
            f.title = title
            f.subtitle = label("im:artist")
            f.excerpt = label("summary")?.truncated(to: 600)
            f.coverURL = apple(art, 1200)
            f.siteName = c == .books ? "Apple Books" : "Apple TV"
            f.meta.year = label("im:releaseDate").flatMap { Int($0.prefix(4)) }
            f.meta.genres = (((r["category"] as? [String: Any])?["attributes"] as? [String: Any])?["label"] as? String).map { [$0] }
            if c == .movies { f.meta.director = f.subtitle }
            return CatalogEntry(c, f, previews: [apple(art, 500)], detail: f.meta.year.map(String.init))
        }
    }

    // MARK: Wikipedia

    static let wikiFields = ["action": "query", "prop": "pageimages|description|pageprops|info|extracts|pageviews", "pvipdays": "2", "pilimit": "50", "inprop": "url", "piprop": "thumbnail", "pithumbsize": "600", "pilicense": "any",
                             "exintro": "1", "explaintext": "1", "exlimit": "20", "ppprop": "wikibase_item", "format": "json", "formatversion": "2"]

    struct WikiPage: Decodable {
        struct Thumb: Decodable { var source: String; var width: Double; var height: Double }
        struct Props: Decodable { var wikibase_item: String? }
        var index: Int?
        var title: String
        var description: String?
        var extract: String?
        var canonicalurl: String?
        var thumbnail: Thumb?
        var pageprops: Props?
        var missing: Bool?
        var pageviews: [String: Int?]?

        func entry(_ c: Catalog, in region: String = "BR") -> CatalogEntry {
            var f = LinkMetadata(url: URL(string: canonicalurl ?? "") ?? URL(string: "https://pt.wikipedia.org")!)
            f.kind = c.kind
            f.siteName = "Wikipédia"
            f.iconURL = URL(string: "https://www.wikipedia.org/static/apple-touch/wikipedia.png")
            let about = description?.nilIfBlank.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            f.excerpt = extract?.nilIfBlank?.truncated(to: 600)
            if let t = thumbnail, t.height > 0 { f.coverURL = URL(string: t.source); f.coverAspect = t.width / t.height }
            guard c != .articles else {
                f.title = title
                f.subtitle = about
                return CatalogEntry(c, f)
            }
            f.title = title.replacing(/\s*\([^)]*\)$/, with: "")
            f.meta.year = (description?.firstMatch(of: /\b(?:19|20)\d\d\b/) ?? title.firstMatch(of: /\b(?:19|20)\d\d\b/) ?? extract?.prefix(400).firstMatch(of: /\b(?:19|20)\d\d\b/)).flatMap { Int($0.0) }
            // "Severance (bra: Ruptura; prt: Separação) é uma série"
            let intro = String((extract ?? "").prefix(400)), here = region == "PT" ? /(?i)\bprt?\s*:\s*([^;)]+)/ : /(?i)\b(?:bra?|prt?\/bra?)(?:\/prt?)?\s*:\s*([^;)]+)/
            let original = intro.prefixMatch(of: /([^(]{1,90}?)\s*\([^)]*?(?:bra?|prt?)(?:\/\w+)?\s*:/).map { String($0.1).trimmingCharacters(in: .whitespaces) }
            var names = [f.title ?? title]
            if c != .games, let local = intro.firstMatch(of: here).map({ String($0.1).trimmingCharacters(in: .whitespaces) })?.nilIfBlank, local.count < 90 {
                f.title = local
                names.append(original ?? local)
            }
            if c == .movies { f.meta.director = description?.firstMatch(of: /(?:dirigido por|realizado por|directed by) (.+)$/).map { String($0.1) }; f.subtitle = f.meta.director }
            var e = CatalogEntry(c, f, detail: f.meta.year.map(String.init))
            e.names = names
            e.fact = pageprops?.wikibase_item
            e.visits = (pageviews ?? [:]).values.reduce(0) { $0 + ($1 ?? 0) }
            return e
        }
    }

    static func wikiPages(_ data: Data) -> [WikiPage] {
        struct Root: Decodable { var query: Q?; struct Q: Decodable { var pages: [WikiPage] } }
        return ((try? JSONDecoder().decode(Root.self, from: data))?.query?.pages ?? []).filter { $0.missing != true && $0.canonicalurl != nil && $0.title.prefixMatch(of: /(?i)(?:lista|anexo|produção|list|production) (?:de|of)\b|anexo:/) == nil }.sorted { ($0.index ?? 0) < ($1.index ?? 0) }
    }

    static func mostRead(_ data: Data) -> [CatalogEntry] {
        struct Root: Decodable { var mostread: Most?; struct Most: Decodable { var articles: [A] } }
        struct A: Decodable {
            struct T: Decodable { var normalized: String }
            struct I: Decodable { var source: String; var width: Double; var height: Double }
            struct U: Decodable { var desktop: D; struct D: Decodable { var page: String } }
            var titles: T
            var description: String?
            var extract: String?
            var thumbnail: I?
            var content_urls: U
        }
        return ((try? JSONDecoder().decode(Root.self, from: data))?.mostread?.articles ?? []).prefix(24).map { a in
            WikiPage(index: nil, title: a.titles.normalized, description: a.description, extract: a.extract, canonicalurl: a.content_urls.desktop.page,
                     thumbnail: a.thumbnail.map { .init(source: $0.source.replacing(/\/\d+px-/, with: "/500px-"), width: $0.width, height: $0.height) }, pageprops: nil, missing: nil).entry(.articles)
        }
    }

    // MARK: TVmaze

    struct Show: Decodable {
        struct Image: Decodable { var original: String? }
        struct Rating: Decodable { var average: Double? }
        struct Channel: Decodable { var name: String }
        struct Embedded: Decodable { var cast: [Role]?; struct Role: Decodable { var person: Channel } }
        var url: String
        var name: String
        var premiered: String?
        var genres: [String]?
        var averageRuntime: Int?
        var rating: Rating?
        var image: Image?
        var summary: String?
        var network: Channel?
        var webChannel: Channel?
        var _embedded: Embedded?

        var entry: CatalogEntry? {
            guard let url = URL(string: url) else { return nil }
            var f = LinkMetadata(url: url)
            f.kind = .movie
            f.title = name
            f.subtitle = (webChannel ?? network)?.name
            f.siteName = "TVmaze"
            f.excerpt = summary.map { HTMLParser.parse($0).innerText.truncated(to: 600) }
            f.coverURL = image?.original.flatMap(URL.init(string:))
            f.meta.year = premiered.flatMap { Int($0.prefix(4)) }
            f.meta.durationSeconds = averageRuntime.map { $0 * 60 }
            f.meta.genres = genres.flatMap { $0.isEmpty ? nil : Array($0.prefix(3)) }
            f.meta.rating = rating?.average
            f.meta.ratingScale = rating?.average == nil ? nil : 10
            f.meta.cast = _embedded?.cast.map { $0.prefix(5).map(\.person.name) }
            return CatalogEntry(.series, f, detail: f.meta.year.map(String.init))
        }
    }

    static func show(_ data: Data) -> CatalogEntry? { (try? JSONDecoder().decode(Show.self, from: data))?.entry }

    static func shows(_ data: Data) -> [CatalogEntry] {
        struct Hit: Decodable { var show: Show }
        let d = JSONDecoder()
        return ((try? d.decode([Hit].self, from: data).map(\.show)) ?? (try? d.decode([Show].self, from: data)) ?? []).compactMap(\.entry)
    }

    // MARK: Steam

    private static func game(_ id: Int, _ name: String, header: String?) -> CatalogEntry {
        var f = LinkMetadata(url: URL(string: "https://store.steampowered.com/app/\(id)")!)
        f.kind = .game
        f.title = name.replacing(/[™®©]/, with: "")
        f.siteName = "Steam"
        f.coverURL = URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/library_600x900_2x.jpg")
        f.coverAspect = 2.0 / 3
        return CatalogEntry(.games, f, previews: [URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/library_600x900.jpg"), header.flatMap(URL.init(string:))], detail: "Steam")
    }

    static func steamResults(_ data: Data) -> [CatalogEntry] {
        struct Root: Decodable { var items: [Row]; struct Row: Decodable { var id: Int; var name: String; var type: String?; var tiny_image: String? } }
        let extras = /(?i)soundtrack|trilha sonora|\bost\b|\bdlc\b|artbook|season pass|\bdemo\b|wallpaper|supporter/
        return ((try? JSONDecoder().decode(Root.self, from: data))?.items ?? []).filter { ($0.type ?? "app") == "app" && !$0.name.contains(extras) }.map { game($0.id, $0.name, header: $0.tiny_image) }
    }

    static func steamSellers(_ data: Data) -> [CatalogEntry] {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        var seen: Set<Int> = []
        return ["top_sellers", "new_releases", "specials"].flatMap { ((root?[$0] as? [String: Any])?["items"] as? [[String: Any]]) ?? [] }.compactMap { r in
            guard r["type"] as? Int == 0, let id = r["id"] as? Int, let name = r["name"] as? String, seen.insert(id).inserted else { return nil }
            return game(id, name, header: r["header_image"] as? String)
        }
    }

    // MARK: GitHub

    static func repositories(_ data: Data) -> [CatalogEntry] {
        struct Root: Decodable { var items: [Repo] }
        struct Repo: Decodable { var html_url: String; var full_name: String; var description: String?; var stargazers_count: Int; var forks_count: Int; var language: String?; var owner: Owner; struct Owner: Decodable { var login: String; var avatar_url: String } }
        return ((try? JSONDecoder().decode(Root.self, from: data))?.items ?? []).compactMap { r in
            guard let url = URL(string: r.html_url) else { return nil }
            var f = LinkMetadata(url: url)
            f.kind = .code
            f.title = r.full_name
            f.subtitle = r.owner.login
            f.excerpt = r.description
            f.siteName = "GitHub"
            f.meta.stars = r.stargazers_count
            f.meta.forks = r.forks_count
            f.meta.programmingLanguage = r.language
            f.meta.avatarURL = r.owner.avatar_url
            return CatalogEntry(.code, f)
        }
    }
}
