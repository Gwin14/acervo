import Foundation
import SwiftData
import Testing
@testable import AcervoKit

@Suite("Catálogos")
struct CatalogTests {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    @Test func filmComesFromWikipediaAsAFilm() {
        let pages = CatalogSearch.wikiPages(data(#"{"query":{"pages":[{"index":2,"title":"Deus É Brasileiro","description":"filme de 2003 dirigido por Carlos Diegues","canonicalurl":"https://pt.wikipedia.org/wiki/Deus"},{"index":1,"title":"Cidade de Deus (filme)","description":"filme brasileiro de 2002","extract":"Texto","canonicalurl":"https://pt.wikipedia.org/wiki/Cidade_de_Deus_(filme)","thumbnail":{"source":"https://u.org/a.jpg","width":339,"height":500}},{"title":"Nada","missing":true}]}}"#)).map { $0.entry(.movies) }
        #expect(pages.map(\.title) == ["Cidade de Deus", "Deus É Brasileiro"])
        #expect(pages[0].found.kind == .movie && pages[0].found.meta.year == 2002 && pages[0].found.coverAspect! < 0.7)
        #expect(pages[1].found.meta.director == "Carlos Diegues")
    }

    @Test func seriesGetsItsLocalName() {
        let wiki = CatalogSearch.wikiPages(data(#"{"query":{"pages":[{"title":"Severance (série de televisão)","description":"série de televisão estadunidense de 2022","extract":"Severance (bra: Ruptura; prt: Separação) é uma série","canonicalurl":"https://pt.wikipedia.org/wiki/S"}]}}"#))
        let show = CatalogSearch.shows(data(#"[{"show":{"url":"https://www.tvmaze.com/shows/1/severance","name":"Severance","premiered":"2022-02-18"}}]"#))[0]
        let here = CatalogSearch.translated(show, by: wiki.map { $0.entry(.series) })
        #expect(here.title == "Ruptura" && here.found.url == show.found.url)
        #expect(CatalogSearch.score(here, for: "severance") == 40 && CatalogSearch.score(here, for: "ruptura") == 40)
        #expect(CatalogSearch.translated(show, by: wiki.map { $0.entry(.series, in: "PT") }).title == "Separação")
        let film = CatalogSearch.wikiPages(data(#"{"query":{"pages":[{"title":"A Origem","extract":"Inception (bra/prt: A Origem) é um filme de 2010","canonicalurl":"https://pt.wikipedia.org/wiki/A"}]}}"#))[0].entry(.movies)
        #expect(film.title == "A Origem" && film.names.contains("Inception"))
    }

    @Test func steamHidesExtras() {
        let r = CatalogSearch.steamResults(data(#"{"items":[{"id":1,"name":"Celeste™","type":"app"},{"id":2,"name":"Celeste Original Soundtrack","type":"app"},{"id":3,"name":"Celeste Bundle","type":"sub"}]}"#))
        #expect(r.map(\.title) == ["Celeste"])
        #expect(r[0].found.url.absoluteString == "https://store.steampowered.com/app/1")
    }

    @Test func storeFeedReadsLabels() {
        let r = CatalogSearch.storeFeed(data(#"{"feed":{"entry":[{"im:name":{"label":"A Odisseia"},"im:image":[{"label":"https://i.com/t.jpg/40x60bb.png"}],"id":{"label":"https://itunes.apple.com/br/movie/a-odisseia/id68?uo=2"},"im:artist":{"label":"Christopher Nolan"},"im:releaseDate":{"label":"2026-07-17T00:00:00-07:00"}}]}}"#), .movies)
        #expect(r.first?.found.url.absoluteString == "https://itunes.apple.com/br/movie/a-odisseia/id68")
        #expect(r.first?.found.coverURL?.absoluteString == "https://i.com/t.jpg/1200x1200bb.jpg")
        #expect(r.first?.found.meta.year == 2026)
    }

    @Test func exactTitleComesFirstAndNothingRepeats() {
        func e(_ t: String, _ u: String, year: Int? = nil) -> CatalogEntry { var f = LinkMetadata(url: URL(string: u)!); f.title = t; f.meta.year = year; return CatalogEntry(.games, f) }
        let r = CatalogSearch.rank([[e("Hades II", "https://a.com/2"), e("Hades", "https://a.com/1"), e("Outra coisa", "https://a.com/3")], [e("Hades", "https://b.com/1"), e("Shades", "https://b.com/2")]], for: "hades")
        #expect(r.map(\.title) == ["Hades", "Hades II", "Shades", "Outra coisa"])
    }

    @Test func idsAreStable() {
        var f = LinkMetadata(url: URL(string: "https://a.com/x?utm_source=1")!), g = f
        f.title = "A"; g.url = URL(string: "https://a.com/x")!
        #expect(CatalogEntry(.books, f).id == CatalogEntry(.books, g).id)
        g.url = URL(string: "https://a.com/y")!
        #expect(CatalogEntry(.books, f).id != CatalogEntry(.books, g).id)
    }

    @MainActor @Test func savingTwiceKeepsOneEvenFromAnotherShop() throws {
        let library = Library(container: try Library.makeContainer(inMemory: true))
        let old = Item(url: URL(string: "https://www.amazon.com.br/dp/8535923691")!, kind: .book, title: "A cabeça do santo")
        old.subtitle = "Socorro Acioli"
        library.context.insert(old)
        var f = LinkMetadata(url: URL(string: "https://books.apple.com/br/book/a-cabeca/id1")!)
        f.title = "A Cabeça do Santo"; f.subtitle = "Socorro Acioli"
        let entry = CatalogEntry(.books, f)
        #expect(library.matches([entry])[entry.id] == old.id)
        #expect(library.save(entry, isLater: true).id == old.id)
        #expect(old.isLater && library.lastArrival?.wasDuplicate == true)
    }
}

/// Talks to the real catalogs. Runs only when asked: ACERVO_LIVE=1 swift test --filter CatalogLive
@Suite("CatalogLive", .enabled(if: ProcessInfo.processInfo.environment["ACERVO_LIVE"] != nil))
struct CatalogLive {
    @Test(arguments: [(Catalog.music, "clube da esquina"), (.books, "cabeça do santo"), (.podcasts, "não inviabilize"), (.code, "swift markdown")])
    func search(_ c: Catalog, _ q: String) async throws {
        let t = Date.now
        let r = try await CatalogSearch(region: "BR", portuguese: true).search(q, in: c)
        print("LIVE \(c.rawValue) “\(q)” \(r.count) in \(String(format: "%.2f", Date.now.timeIntervalSince(t)))s: " + r.prefix(5).map { "\($0.title) [\($0.found.subtitle ?? "-"), \($0.detail ?? "-"), \($0.previews.count)]" }.joined(separator: "; "))
        #expect(!r.isEmpty)
    }

    /// One at a time: Wikipedia counts how fast questions arrive.
    @Test func wikipedia() async throws {
        for (c, q) in [(Catalog.movies, "o poderoso chefão"), (.movies, "star wars"), (.series, "ruptura"), (.games, "zelda"), (.games, "hollow knight")] {
            let r = try await CatalogSearch(region: "BR", portuguese: true).search(q, in: c)
            print("WIKI \(c.rawValue) “\(q)” \(r.count): " + r.prefix(6).map { "\($0.title) [\($0.found.subtitle ?? "-"), \($0.detail ?? "-"), \($0.previews.count)]" }.joined(separator: "; "))
            try await Task.sleep(for: .seconds(1.5))
        }
        for (u, k) in [("https://pt.wikipedia.org/wiki/Cidade_de_Deus_(filme)", ItemKind.movie), ("https://pt.wikipedia.org/wiki/The_Legend_of_Zelda:_Breath_of_the_Wild", .game), ("https://www.tvmaze.com/shows/44933/severance", .movie)] {
            let d = try #require(await CatalogSearch(region: "BR", portuguese: true).details(of: URL(string: u)!, kind: k))
            print("WIKI DETAILS \(d.title ?? "-") | \(d.subtitle ?? "-") | \(d.meta.year ?? 0) | \(d.meta.runtimeText ?? "-") | \(d.meta.director ?? "-") | \(d.meta.cast ?? []) | \(d.meta.platform ?? "-") | \(d.excerpt?.prefix(70) ?? "-")")
            try await Task.sleep(for: .seconds(1.5))
        }
    }

    @Test(arguments: Catalog.allCases) func chart(_ c: Catalog) async throws {
        let r = try await CatalogSearch(region: "BR", portuguese: true).chart(c)
        print("CHART \(c.rawValue) \(r.count): " + r.prefix(4).map { "\($0.title) [\($0.found.subtitle ?? "-"), \($0.previews.first?.absoluteString.suffix(40) ?? "-")]" }.joined(separator: "; "))
        #expect(r.count > 5)
    }
}
