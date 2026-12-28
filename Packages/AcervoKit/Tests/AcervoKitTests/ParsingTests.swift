import Foundation
import Testing
@testable import AcervoKit

@Suite("Links")
struct URLTests {
    @Test func youTubeDescriptionKeepsLines() {
        let html = #"{"videoDetails":{"shortDescription":"Uma \"linha\"\n0:00 Início\nFim","isCrawlable":true}}"#
        #expect(YouTube.fullDescription(in: html) == "Uma \"linha\"\n0:00 Início\nFim")
        #expect(YouTube.fullDescription(in: "nada") == nil)
    }

    @Test func cleansTrackers() {
        let u = URLNormalizer.clean(URL(string: "https://youtu.be/dQw4w9WgXcQ?si=abc&t=10")!)
        #expect(u.absoluteString == "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10")
        #expect(URLNormalizer.clean(URL(string: "https://www.amazon.com.br/Dom-Casmurro/dp/8535914846/ref=sr_1?utm_source=x")!).absoluteString == "https://www.amazon.com.br/dp/8535914846")
    }

    @Test func sameLinkSameKey() {
        let a = URLNormalizer.key(for: URL(string: "https://www.site.com/a/?utm_source=x&b=2&a=1")!)
        let b = URLNormalizer.key(for: URL(string: "http://site.com/a?a=1&b=2#:~:text=oi")!)
        #expect(a == b)
    }

    @Test(arguments: [
        ("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC", ItemKind.music),
        ("https://open.spotify.com/episode/abc", .podcast),
        ("https://music.apple.com/br/album/x/123?i=9", .music),
        ("https://www.amazon.com.br/dp/8535914846", .book),
        ("https://www.amazon.com.br/dp/B0C1234567", .product),
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", .video),
        ("https://letterboxd.com/film/parasite-2019/", .movie),
        ("https://store.steampowered.com/app/367520/Hollow_Knight/", .game),
        ("https://github.com/apple/swift", .code),
        ("https://x.com/jack/status/20", .social),
        ("https://mastodon.social/@Gargron/109999999999999999", .social),
        ("https://pt.wikipedia.org/wiki/Machado_de_Assis", .article),
        ("https://site.com/foto.JPG", .image),
    ])
    func classifiesByAddress(_ address: String, _ kind: ItemKind) {
        #expect(KindResolver.kind(forAddress: URL(string: address)!) == kind)
    }

    /// Priced software stays a link; a priced thing is a product.
    @Test func misspelledNamesFollowTheTitle() {
        let names = "Clube da Esquina Milton Nascimento & Lô Borges"
        #expect(Intelligence.topics(["lô borgues", "mpb", "Milton Nacimento", "clube da esquina"], names: names) == ["lô borges", "mpb", "milton nascimento", "clube da esquina"])
        #expect(Intelligence.topics(["arquitetura"], names: "Architecture today") == ["arquitetura"])
        #expect(Intelligence.distance("casa", "casas") == 1)
    }

    @Test func wikiNoticesStayOut() throws {
        let line = "Foi um arquiteto brasileiro, considerado uma das figuras centrais da arquitetura moderna. "
        let html = "<html><body><div class='mw-parser-output'><table class='box-Mais_notas metadata ambox ambox-content'><tr><td><div class='mbox-text'>Esta página cita fontes, mas não cobrem todo o conteúdo.</div></td></tr></table>" + String(repeating: "<p>\(line)\(line)\(line)</p>", count: 6) + "</div></body></html>"
        let doc = try #require(ReaderExtractor.extract(from: HTMLParser.parse(html), url: URL(string: "https://pt.wikipedia.org/wiki/Oscar_Niemeyer")!))
        #expect(!doc.plainText.contains("não cobrem"))
        #expect(doc.plainText.contains("figuras centrais"))
    }

    @Test func pricedPages() {
        let url = URL(string: "https://example.com/pricing")!
        var m = LinkMetadata(url: url)
        m.meta.price = "US$ 8"
        #expect(KindResolver.kind(for: url, ogType: "website", ldTypes: ["SoftwareApplication"], metadata: m) == .link)
        #expect(KindResolver.kind(for: url, ogType: "website", ldTypes: [], metadata: m) == .product)
    }

    @Test func textKinds() {
        #expect(KindResolver.kind(forText: "Comprar pão e leite amanhã") == .note)
        #expect(KindResolver.kind(forText: "func soma(a: Int) -> Int {\n  return a + 1\n}") == .code)
        #expect(URLNormalizer.isOnlyURL("apple.com/br"))
        #expect(!URLNormalizer.isOnlyURL("veja apple.com/br depois"))
    }
}

@Suite("Títulos")
struct TitleTests {
    @Test(arguments: [
        ("Lina Bo Bardi – Wikipédia, a enciclopédia livre", nil, "https://pt.wikipedia.org/wiki/Lina_Bo_Bardi", "Lina Bo Bardi"),
        ("O fim | Opinion | The Guardian", nil, "https://www.theguardian.com/a", "O fim | Opinion"),
        ("Homem-Aranha - De volta ao lar", nil, "https://www.example.com/a", "Homem-Aranha - De volta ao lar"),
        ("Hades II no Steam", "Steam", "https://store.steampowered.com/app/1", "Hades II no Steam"),
        ("X", "X", "https://x.com/a", "X"),
    ] as [(String, String?, String, String)])
    func tidy(_ c: (String, String?, String, String)) {
        #expect(MetadataService.tidy(c.0, site: c.1, url: URL(string: c.2)!) == c.3)
    }
}

@Suite("HTML")
struct HTMLTests {
    static let page = """
    <!doctype html><html lang="pt-BR"><head><title>Título | Jornal</title>
    <meta property="og:title" content="O caf&eacute; &amp; a cidade | Jornal"><meta property="og:type" content="article">
    <meta property="og:site_name" content="Jornal"><meta property="og:image" content="/capa.jpg">
    <meta property="og:image:width" content="1200"><meta property="og:image:height" content="600">
    <meta property="og:description" content="Uma reportagem.">
    <link rel="alternate" type="application/rss+xml" href="/feed.xml"><link rel="apple-touch-icon" sizes="180x180" href="/icon.png">
    <script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"NewsArticle","author":{"@type":"Person","name":"Ana Lima"},"datePublished":"2026-03-01T10:00:00Z"}]}</script>
    </head><body><nav><a href="/">Início</a></nav><div class="sidebar"><p>Assine agora nossa newsletter, com tudo, todo dia, sem parar, já.</p></div>
    <article><h1>O café &amp; a cidade</h1><p>PARA</p>
    <h2>Origem</h2><ul><li>Um<li>Dois <b>fortes</b></ul><blockquote><p>Citação importante de alguém.</p></blockquote>
    <pre><code class="language-swift">let a = 1\n  let b = 2</code></pre><figure><img src="a.jpg" width="800" height="400"><figcaption>Legenda</figcaption></figure></article>
    <footer>fim</footer></body></html>
    """.replacingOccurrences(of: "<p>PARA</p>", with: (0..<8).map { "<p>Parágrafo \($0) com <a href='/x'>link</a>, várias vírgulas, texto longo o bastante, e <em>ênfase</em> para contar como conteúdo de verdade nesta página de teste.</p>" }.joined())

    @Test func metadata() {
        let url = URL(string: "https://jornal.com/cafe")!
        let m = PageMetadataExtractor.extract(from: HTMLParser.parse(Self.page), url: url)
        #expect(m.title == "O café & a cidade | Jornal")
        #expect(m.kind == .article)
        #expect(m.subtitle == "Ana Lima")
        #expect(m.coverURL?.absoluteString == "https://jornal.com/capa.jpg")
        #expect(m.coverAspect == 2)
        #expect(m.iconURL?.absoluteString == "https://jornal.com/icon.png")
        #expect(m.meta.feedURLs == ["https://jornal.com/feed.xml"])
        #expect(m.meta.openGraph?["og:type"] == "article")
        #expect(MetadataService.tidy(m.title!, site: "Jornal", url: URL(string: "https://exemplo.com/a")!) == "O café & a cidade")
    }

    @Test func reader() throws {
        let url = URL(string: "https://jornal.com/cafe")!
        var meta = LinkMetadata(url: url); meta.title = "O café & a cidade"
        let doc = try #require(ReaderExtractor.extract(from: HTMLParser.parse(Self.page), url: url, metadata: meta))
        #expect(!doc.plainText.contains("newsletter"))
        #expect(!doc.plainText.contains("Início"))
        #expect(doc.blocks.first?.plainText?.hasPrefix("Parágrafo 0 com link,") == true)
        #expect(doc.blocks.contains { if case .list(let l) = $0 { l.count == 2 && l[1].runs.count == 2 } else { false } })
        #expect(doc.blocks.contains { if case .quote = $0 { true } else { false } })
        #expect(doc.blocks.contains(.code("let a = 1\n  let b = 2", language: "swift")))
        #expect(doc.blocks.contains(.image(url: URL(string: "https://jornal.com/a.jpg")!, caption: "Legenda", aspect: 2)))
    }

    @Test func survivesBrokenMarkup() {
        let root = HTMLParser.parse("<p>a < b <b>c<p>d</b></p><img src=x.png alt='oi'><br/><!-- x --><div")
        #expect(root.innerText.contains("a < b"))
        #expect(root.all("img").first?["src"] == "x.png")
        #expect(HTMLEntities.decode("Tom &amp; Jerry &#8212; &#x1F600; &naoexiste; &") == "Tom & Jerry — 😀 &naoexiste; &")
    }

    @Test func prices() {
        #expect(PriceFormatting.format(amount: "1.299,90", currency: "BRL")?.contains("90") == true)
        #expect(DateParsing.isoDuration("PT2H19M") == 8340)
        #expect(DateParsing.isoDuration("PT214S") == 214)
        #expect(DateParsing.clock("1:02:03") == 3723)
    }
}

@Suite("Feeds")
struct FeedTests {
    @Test func rssPodcast() throws {
        let xml = """
        <?xml version="1.0"?><rss xmlns:itunes="x" xmlns:content="y"><channel><title>Café &amp; Prosa</title><link>https://cafe.com</link><description>Papo</description>
        <item><title>Ep 1</title><guid>1</guid><link>https://cafe.com/1</link><pubDate>Mon, 02 Mar 2026 08:00:00 GMT</pubDate>
        <enclosure url="https://cafe.com/1.mp3" type="audio/mpeg" length="1"/><itunes:duration>1:02:03</itunes:duration><description><![CDATA[<p>Oi <img src="https://cafe.com/i.jpg" width="300"></p>]]></description></item></channel></rss>
        """
        let f = try FeedParser.parse(Data(xml.utf8), url: URL(string: "https://cafe.com/feed")!)
        #expect(f.title == "Café & Prosa")
        #expect(f.kind == .podcast)
        #expect(f.entries[0].durationSeconds == 3723)
        #expect(f.entries[0].imageURL?.absoluteString == "https://cafe.com/i.jpg")
        #expect(f.entries[0].excerpt == "Oi")
    }

    @Test func atomYouTube() throws {
        let xml = """
        <feed xmlns:yt="a" xmlns:media="b" xmlns="http://www.w3.org/2005/Atom"><title>Canal</title><link rel="alternate" href="https://www.youtube.com/channel/UC1"/>
        <entry><id>yt:video:abc</id><yt:videoId>abcdefghijk</yt:videoId><title>Vídeo</title><link rel="alternate" href="https://www.youtube.com/watch?v=abcdefghijk"/><author><name>Canal</name></author>
        <published>2026-03-01T10:00:00+00:00</published><media:group><media:thumbnail url="https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg"/><media:description>Desc</media:description></media:group></entry></feed>
        """
        let f = try FeedParser.parse(Data(xml.utf8), url: URL(string: "https://www.youtube.com/feeds/videos.xml")!)
        #expect(f.kind == .videos)
        #expect(f.entries[0].videoID == "abcdefghijk")
        #expect(f.entries[0].author == "Canal")
        #expect(f.entries[0].excerpt == "Desc")
        #expect(throws: (any Error).self) { try FeedParser.parse(Data("<html></html>".utf8), url: URL(string: "https://a.com")!) }
    }
}
