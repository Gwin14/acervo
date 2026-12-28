import Foundation

/// Decides what a link is. The address answers first because it is instant and
/// works offline; page data settles whatever the address leaves open.
public enum KindResolver {
    public static func kind(for url: URL, ogType: String?, ldTypes: Set<String>, metadata: LinkMetadata) -> ItemKind {
        if let k = kind(forAddress: url) { return k }

        func has(_ names: String...) -> Bool { !ldTypes.isDisjoint(with: names) }
        if has("Movie", "TVSeries", "TVEpisode", "TVSeason") { return .movie }
        if has("VideoGame") { return .game }
        if has("Book") { return .book }
        if has("MusicAlbum", "MusicRecording", "MusicPlaylist", "MusicGroup") { return .music }
        if has("PodcastEpisode", "PodcastSeries") { return .podcast }
        if has("Product", "ProductGroup") { return .product }
        if has("SoftwareSourceCode") { return .code }

        let og = ogType?.lowercased() ?? ""
        if og.hasPrefix("music") { return .music }
        if og.hasPrefix("book") { return .book }
        if og == "video.movie" || og == "video.tv_show" || og == "video.episode" { return .movie }
        if og.hasPrefix("video") { return .video }
        // A subscription price does not turn an app's site into a thing on a shelf.
        let isSoftware = has("SoftwareApplication", "WebApplication", "MobileApplication")
        if og.contains("product") || metadata.meta.price != nil && !isSoftware { return .product }
        if og == "game" { return .game }
        if has("NewsArticle", "BlogPosting", "Article", "TechArticle", "Report", "ScholarlyArticle", "Recipe") || og == "article" { return .article }
        if has("VideoObject"), metadata.meta.durationSeconds != nil { return .video }
        return .link
    }

    /// Address only. Returns nil when the host is not decisive.
    public static func kind(forAddress url: URL) -> ItemKind? {
        let host = URLNormalizer.displayHost(url)
        let path = url.path().lowercased()
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "gif", "webp", "heic", "avif", "bmp", "tiff"].contains(ext) { return .image }
        if ["mp4", "mov", "m4v", "webm", "m3u8"].contains(ext) { return .video }
        if ["mp3", "m4a", "aac", "flac", "wav", "ogg"].contains(ext) { return .music }
        if ext == "pdf" { return .article }

        func on(_ domains: String...) -> Bool { domains.contains { host == $0 || host.hasSuffix("." + $0) } }

        if on("open.spotify.com") { return path.contains("/episode/") || path.contains("/show/") ? .podcast : .music }
        if on("music.apple.com", "soundcloud.com", "bandcamp.com", "tidal.com", "deezer.com", "music.youtube.com", "last.fm", "discogs.com", "audiomack.com", "beatport.com", "qobuz.com", "rateyourmusic.com", "album.link", "song.link") { return .music }
        if on("podcasts.apple.com", "overcast.fm", "pca.st", "pocketcasts.com", "castbox.fm", "castro.fm", "podcasts.google.com") { return .podcast }
        if on("books.apple.com", "openlibrary.org", "skoob.com.br", "estantevirtual.com.br", "thestorygraph.com", "audible.com", "audible.com.br", "bookshop.org", "companhiadasletras.com.br", "literal.club") { return .book }
        if on("goodreads.com") { return path.contains("/book/") ? .book : nil }
        if on("play.google.com") {
            if path.contains("/store/books") { return .book }
            if path.contains("/store/movies") { return .movie }
            return path.contains("/store/apps") ? .product : nil
        }
        if host.contains("amazon.") || on("a.co", "amzn.to") {
            if let asin = URLNormalizer.asin(in: url), asin.first?.isNumber == true { return .book }
            return .product
        }

        if on("youtube.com", "youtube-nocookie.com") {
            return path.hasPrefix("/watch") || path.hasPrefix("/shorts/") || path.hasPrefix("/live/") || path.hasPrefix("/playlist") || path.hasPrefix("/embed/") ? .video : .link
        }
        if on("youtu.be", "vimeo.com", "twitch.tv", "dailymotion.com", "ted.com", "loom.com", "nebula.tv", "globoplay.globo.com", "streamable.com", "wistia.com") { return .video }
        if on("imdb.com") { return path.contains("/title/") ? .movie : nil }
        if on("letterboxd.com", "boxd.it") { return path.contains("/film/") || on("boxd.it") ? .movie : nil }
        if on("themoviedb.org", "thetvdb.com", "trakt.tv") { return path.contains("/movie") || path.contains("/tv") || path.contains("/show") ? .movie : nil }
        if on("rottentomatoes.com") { return path.hasPrefix("/m/") || path.hasPrefix("/tv/") ? .movie : nil }
        if on("netflix.com", "primevideo.com", "tv.apple.com", "max.com", "hbomax.com", "disneyplus.com", "mubi.com", "justwatch.com", "filmow.com", "adorocinema.com", "criterionchannel.com", "criterion.com") { return .movie }

        if on("store.steampowered.com", "steamcommunity.com", "epicgames.com", "gog.com", "itch.io", "store.playstation.com", "igdb.com", "howlongtobeat.com", "backloggd.com", "nuuvem.com", "roblox.com") { return .game }
        if on("playstation.com", "xbox.com", "nintendo.com") { return path.contains("/games") || path.contains("/store") || path.contains("/products") ? .game : nil }
        if on("metacritic.com") {
            if path.contains("/game/") { return .game }
            return path.contains("/movie/") || path.contains("/tv/") ? .movie : (path.contains("/music/") ? .music : nil)
        }

        if on("github.com", "gitlab.com", "bitbucket.org", "gist.github.com", "codeberg.org", "sr.ht", "codepen.io", "codesandbox.io", "stackblitz.com", "stackoverflow.com", "npmjs.com", "pypi.org", "crates.io", "replit.com", "jsfiddle.net", "swiftpackageindex.com", "rubygems.org", "pkg.go.dev", "huggingface.co", "raycast.com/extensions") {
            return on("github.com") && (path.hasPrefix("/blog") || path.hasPrefix("/features")) ? .article : .code
        }
        if on("x.com", "twitter.com") { return path.contains("/status/") || path.split(separator: "/").count == 1 ? .social : nil }
        if on("threads.net", "threads.com", "bsky.app", "instagram.com", "tiktok.com", "facebook.com", "fb.watch", "tumblr.com", "truthsocial.com", "warpcast.com", "news.ycombinator.com") { return .social }
        if on("reddit.com", "redd.it") { return .social }
        if on("linkedin.com") { return path.contains("/posts/") || path.contains("/feed/") ? .social : (path.contains("/pulse/") ? .article : nil) }
        if path.firstMatch(of: /^\/@[^\/]+\/\d{10,}$/) != nil { return .social } // Mastodon and friends

        if on("unsplash.com") { return path.contains("/photos/") ? .image : nil }
        if on("pinterest.com", "pin.it", "br.pinterest.com") { return path.contains("/pin/") || on("pin.it") ? .image : nil }
        if on("dribbble.com") { return path.contains("/shots/") ? .image : nil }
        if on("flickr.com", "500px.com", "artstation.com", "behance.net", "cosmos.so", "are.na", "imgur.com", "deviantart.com", "giphy.com", "tenor.com") { return .image }

        if on("mercadolivre.com.br", "mercadolibre.com", "magazineluiza.com.br", "shopee.com.br", "aliexpress.com", "ebay.com", "etsy.com", "kabum.com.br", "americanas.com.br", "casasbahia.com.br", "ikea.com", "shein.com", "zara.com", "nike.com", "adidas.com.br", "enjoei.com.br", "olx.com.br", "walmart.com", "bestbuy.com", "target.com", "producthunt.com", "apps.apple.com") {
            return path.count > 1 ? .product : nil
        }
        if on("wikipedia.org", "medium.com", "substack.com", "nytimes.com", "theguardian.com", "folha.uol.com.br", "g1.globo.com", "bbc.com", "theverge.com", "wired.com", "newyorker.com", "piaui.folha.uol.com.br", "nexojornal.com.br", "arxiv.org", "tabnews.com.br", "dev.to", "aeon.co", "economist.com", "theatlantic.com", "bloomberg.com", "archive.is", "paulgraham.com") {
            return path.count > 1 ? .article : nil
        }
        return nil
    }

    /// Text without a link: snippet or note?
    public static func kind(forText text: String) -> ItemKind {
        let markers = ["func ", "let ", "const ", "var ", "import ", "def ", "class ", "=>", "();", "{\n", "</", "#include", "SELECT ", "return ", "public ", "console.log", "npm ", "brew ", "git "]
        let hits = markers.reduce(0) { $0 + (text.contains($1) ? 1 : 0) }
        let lines = text.split(separator: "\n")
        let codeLines = lines.count { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            return t.hasSuffix(";") || t.hasSuffix("{") || t.hasSuffix("}") || t.hasPrefix("//") || t.hasPrefix("#!") || t.hasSuffix("):")
        }
        if hits >= 3 || (lines.count >= 2 && hits >= 1 && codeLines * 3 >= lines.count) { return .code }
        return .note
    }
}
