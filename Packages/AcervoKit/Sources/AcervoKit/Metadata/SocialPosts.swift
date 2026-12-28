import Foundation
import WebKit

/// Networks answer a plain request with an empty shell or a sign-in wall. What they do offer to everyone is the version
/// of a post made to be embedded in other sites, so that is what gets read here.
enum SocialNetwork: String, CaseIterable, Sendable {
    case x, instagram, threads, facebook, linkedin, reddit, tiktok

    var name: String {
        switch self {
        case .x: "X"
        case .instagram: "Instagram"
        case .threads: "Threads"
        case .facebook: "Facebook"
        case .linkedin: "LinkedIn"
        case .reddit: "Reddit"
        case .tiktok: "TikTok"
        }
    }

    /// The post an address points to, and where its embeddable version lives.
    struct Post: Equatable, Sendable {
        var network: SocialNetwork
        var embed: URL
        var handle: String?
        var date: Date?
    }

    static func post(at url: URL) -> Post? {
        let host = URLNormalizer.displayHost(url), p = url.pathComponents.filter { $0 != "/" }
        func on(_ d: String) -> Bool { host == d || host.hasSuffix("." + d) }
        func after(_ names: String...) -> String? { p.firstIndex { names.contains($0) }.flatMap { $0 + 1 < p.count ? p[$0 + 1] : nil } }

        if on("x.com") || on("twitter.com") {
            guard let id = after("status", "statuses"), let n = UInt64(id) else { return nil }
            let handle = p[0] == "i" ? nil : "@" + p[0]
            // Ids carry the moment they were made, except the very old ones.
            let date = n > 30_000_000_000 ? Date(timeIntervalSince1970: Double((n >> 22) + 1_288_834_974_657) / 1000) : nil
            return Post(network: .x, embed: URL(string: "https://platform.twitter.com/embed/Tweet.html?id=\(n)&dnt=true&hideThread=true")!, handle: handle, date: date)
        }
        if on("instagram.com") {
            guard let code = after("p", "reel", "reels", "tv"), let safe = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_"))) else { return nil }
            return Post(network: .instagram, embed: URL(string: "https://www.instagram.com/p/\(safe)/embed/captioned/")!, date: metaDate(code))
        }
        if on("threads.net") || on("threads.com") {
            guard let code = after("post", "t"), let who = p.first(where: { $0.hasPrefix("@") }) else { return nil }
            return Post(network: .threads, embed: URL(string: "https://www.threads.com")!.appending(path: "\(who)/post/\(code)/embed"), handle: who, date: metaDate(code))
        }
        if on("facebook.com") || on("fb.watch") {
            guard p.count > 1 || url.query() != nil || on("fb.watch") else { return nil }
            let isVideo = on("fb.watch") || p.contains { ["videos", "reel", "watch"].contains($0) }
            var c = URLComponents(string: "https://www.facebook.com/plugins/\(isVideo ? "video" : "post").php")!
            c.queryItems = [.init(name: "href", value: url.absoluteString), .init(name: "show_text", value: "true"), .init(name: "width", value: "500")]
            return c.url.map { Post(network: .facebook, embed: $0) }
        }
        if on("linkedin.com") {
            guard let m = url.absoluteString.removingPercentEncoding?.firstMatch(of: /(activity|share|ugcPost)[-:](\d{15,})/), let n = UInt64(m.2) else { return nil }
            return Post(network: .linkedin, embed: URL(string: "https://www.linkedin.com/embed/feed/update/urn:li:\(m.1):\(n)")!, date: Date(timeIntervalSince1970: Double(n >> 22) / 1000))
        }
        if on("reddit.com") {
            guard p.contains("comments"), var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            c.host = "embed.reddit.com"; c.query = nil; c.fragment = nil
            return c.url.map { Post(network: .reddit, embed: $0, handle: after("r").map { "r/\($0)" }) }
        }
        if on("tiktok.com") {
            // The embeddable player hides behind a limit of visits, but the page of the video is open to anyone.
            guard let id = after("video", "photo"), let n = UInt64(id), let who = p.first, who.hasPrefix("@") else { return nil }
            return Post(network: .tiktok, embed: URL(string: "https://www.tiktok.com")!.appending(path: "\(who)/video/\(n)"), handle: who, date: Date(timeIntervalSince1970: Double(n >> 32)))
        }
        return nil
    }

    /// Instagram and Threads write the id of a post, and with it the date, in base 64.
    private static func metaDate(_ code: String) -> Date? {
        let digits = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard code.count == 11 else { return nil }
        var id: UInt64 = 0
        for ch in code { guard let v = digits.firstIndex(of: ch) else { return nil }; id = (id << 6) | UInt64(v) }
        let date = Date(timeIntervalSince1970: Double((id >> 23) + 1_314_220_021_721) / 1000)
        return date < .now ? date : nil
    }

    /// Share buttons hand out short addresses that say nothing until they are followed.
    static func isShortLink(_ url: URL) -> Bool {
        let host = URLNormalizer.displayHost(url), p = url.pathComponents.filter { $0 != "/" }
        if ["t.co", "lnkd.in", "redd.it", "vm.tiktok.com", "vt.tiktok.com", "fb.me"].contains(host) { return true }
        if host.hasSuffix("reddit.com") { return p.contains("s") && !p.contains("comments") }
        if host.hasSuffix("tiktok.com") { return p.first == "t" }
        return (host.hasSuffix("facebook.com") || host.hasSuffix("instagram.com")) && p.first == "share"
    }

    /// Runs in the page. Answers only when the post is there.
    var script: String {
        let find = switch self {
        case .x: """
            const t = q('[data-testid="tweetText"]'), first = q('img[src*="/profile_images/"]');
            if (!first && !t) return null;
            const lines = document.body.innerText.split('\\n').map(s => s.trim()).filter(Boolean);
            const at = lines.findIndex(l => /^@\\w+$/.test(l));
            const media = [...document.querySelectorAll('img')].find(i => /twimg\\.com\\/(media|card_img|ext_tw_video_thumb|amplify_video_thumb|tweet_video_thumb)/.test(i.src));
            const poster = q('video[poster]');
            return out({ name: at > 0 ? lines[at - 1] : null, handle: at >= 0 ? lines[at] : null, text: words(t),
              avatar: first && first.src.replace(/_(x96|bigger|normal|mini)\\./, '_400x400.'),
              image: media ? media.src.replace(/name=\\w+/, 'name=large') : poster && poster.poster, date: q('time') && q('time').dateTime });
            """
        case .instagram: """
            const c = q('.Caption'), u = q('.CaptionUsername') || q('.UsernameText') || q('.Username');
            const pic = q('img.EmbeddedMediaImage') || q('.EmbeddedMedia img'), poster = q('video[poster]');
            if (!pic && !poster && !c) return null;
            const face = q('.Avatar img') || q('a.Avatar img') || [...document.images].find(i => /t51\\.[\\d-]+-19\\//.test(i.src));
            const name = u && u.textContent.trim();
            return out({ name, handle: name && '@' + name, text: words(c, '.CaptionUsername,.CaptionComments'), avatar: face && face.src, image: pic ? pic.src : poster && poster.poster });
            """
        case .threads: """
            const t = q('.BodyTextContainer'), u = q('.AuthorIdentity'), face = q('.AvatarContainer img');
            if (!u) return null;
            const pic = [...document.images].find(i => i !== face && !/-19\\//.test(i.src) && Math.max(i.naturalWidth, i.width) > 140), poster = q('video[poster]');
            const name = u.innerText.trim().split('\\n')[0];
            return out({ name, handle: '@' + name, text: words(t), avatar: face && face.src, image: pic ? pic.src : poster && poster.poster });
            """
        case .facebook: """
            const t = q('[data-testid="post_message"]') || q('.userContent'), who = q('a[title] img[aria-label]') || q('img[aria-label][role="img"]');
            const time = q('abbr[data-utime]');
            if (!t && !time) return null;
            const pic = [...document.images].find(i => i !== who && /fbcdn/.test(i.src) && !/rsrc\\.php|emoji/.test(i.src) && i.naturalWidth > 200), poster = q('video[poster]');
            return out({ name: who && who.getAttribute('aria-label'), text: words(t, '.text_exposed_hide,.see_more_link'), avatar: who && who.src,
              image: pic ? pic.src : poster && poster.poster, date: time && new Date(time.dataset.utime * 1000).toISOString() });
            """
        case .linkedin: """
            const url = e => e && (e.dataset.delayedUrl || e.src || (getComputedStyle(e).backgroundImage.match(/url\\("?(.*?)"?\\)/) || [])[1]);
            const who = q('[data-tracking-control-name="public_post_embed_feed-actor-name"]') || q('[data-test-id="main-feed-activity-embed-card__entity-lockup"] a[aria-label]');
            const t = q('[data-test-id="main-feed-activity-embed-card__commentary"]');
            if (!who && !t) return null;
            const face = q('[data-test-id="main-feed-activity-embed-card__entity-lockup"] [data-delayed-url*="media.licdn.com"], [data-test-id="main-feed-activity-embed-card__entity-lockup"] [style*="media.licdn.com"], [data-test-id="main-feed-activity-embed-card__entity-lockup"] img');
            const pic = [...document.querySelectorAll('article img')].find(i => i !== face && /media\\.licdn\\.com/.test(url(i) || '') && !/profile-displayphoto|company-logo/.test(url(i)));
            const poster = q('video[data-poster-url]') || q('video[poster]');
            return out({ name: who && who.textContent.trim(), text: words(t), avatar: url(face), image: pic ? url(pic) : poster && (poster.dataset.posterUrl || poster.poster) });
            """
        case .reddit: """
            const h = q('#embed-title h1') || q('h1');
            if (!h) return null;
            const face = q('img[alt="subreddit icon"]'), by = q('a[href*="/user/"]');
            const pic = [...document.images].find(i => /(preview|external-preview|i)\\.redd\\.it/.test(i.src)), poster = q('[poster*="redd.it"]');
            return out({ title: h.textContent.trim(), name: by && 'u/' + by.textContent.trim(), text: words(q('[id$="-post-rtjson-content"]')), avatar: face && face.src,
              image: pic ? pic.src : poster && poster.getAttribute('poster'), date: q('time') && q('time').dateTime });
            """
        case .tiktok: """
            const data = q('#__UNIVERSAL_DATA_FOR_REHYDRATION__');
            if (!data) return null;
            const v = ((JSON.parse(data.textContent).__DEFAULT_SCOPE__ || {})['webapp.video-detail'] || {}).itemInfo, i = v && v.itemStruct;
            if (!i || !i.author) return null;
            const photo = i.imagePost && i.imagePost.images && i.imagePost.images[0];
            return out({ name: i.author.nickname, handle: '@' + i.author.uniqueId, text: i.desc && i.desc.trim(), avatar: i.author.avatarMedium || i.author.avatarLarger || i.author.avatarThumb,
              image: photo ? photo.imageURL.urlList[0] : i.video && (i.video.originCover || i.video.cover) });
            """
        }
        return Self.helpers + find
    }

    private static let helpers = """
    const q = s => document.querySelector(s);
    const out = o => JSON.stringify(Object.fromEntries(Object.entries(o).filter(([, v]) => typeof v === 'string' && v)));
    const words = (e, without) => {
      if (!e) return null;
      const c = e.cloneNode(true);
      if (without) c.querySelectorAll(without).forEach(x => x.remove());
      const read = n => {
        if (n.nodeType === 3) return n.data.replace(/[ \\t]*\\n[ \\t]*/g, m => keeps ? m : ' ');
        if (n.nodeName === 'IMG') return n.alt || '';
        if (n.nodeName === 'BR') return '\\n';
        const s = [...n.childNodes].map(read).join('');
        return /^(P|LI|BLOCKQUOTE)$/.test(n.nodeName) ? s.trim() + '\\n\\n' : s;
      };
      const keeps = /pre/.test(getComputedStyle(e).whiteSpace);
      return read(c).replace(/\\u00a0/g, ' ').replace(/ +\\n/g, '\\n').replace(/\\n +/g, '\\n').replace(/\\n{3,}/g, '\\n\\n').trim();
    };

    """
}

private struct EmbeddedPost: Decodable, Sendable, Equatable {
    var name, handle, title, text, avatar, image, date: String?
}

extension SocialNetwork.Post {
    /// What the embedded version shows. Nil when the post is private or gone.
    func read(from url: URL) async -> LinkMetadata? {
        guard let json = await EmbedReader.read(embed, script: network.script), let e = try? JSONDecoder().decode(EmbeddedPost.self, from: Data(json.utf8)),
              e.text != nil || e.image != nil || e.title != nil else { return nil }
        var out = LinkMetadata(url: url)
        out.kind = .social
        out.siteName = network.name
        out.meta.network = network.name
        out.subtitle = e.name
        out.meta.handle = handle ?? e.handle
        out.meta.avatarURL = e.avatar
        out.meta.publishedAt = e.date.flatMap(DateParsing.parse) ?? date
        let body = [e.title, e.text].compactMap { $0?.nilIfBlank }.joined(separator: "\n\n")
        out.body = body.nilIfBlank
        out.title = (e.title ?? body).collapsedWhitespace.truncated(to: 90).nilIfBlank ?? e.name.map { String(localized: "Post de \($0)") }
        out.coverURL = e.image.flatMap(URL.init(string:))
        return out
    }
}

/// Opens an embed in an invisible page and asks for the post until it shows up.
@MainActor
enum EmbedReader {
    /// Each page is a process of its own, so only a couple at a time.
    private static var open = 0
    private static var line: [CheckedContinuation<Void, Never>] = []

    /// Nobody sees this page, so nobody should hear it either.
    private static let silence = """
    HTMLMediaElement.prototype.play = function () { this.muted = true; return Promise.reject(new DOMException('', 'NotAllowedError')); };
    document.addEventListener('play', e => { e.target.muted = true; e.target.pause(); }, true);
    """

    static func read(_ url: URL, script: String, timeout: Duration = .seconds(14)) async -> String? {
        if open >= 2 { await withCheckedContinuation { line.append($0) } } else { open += 1 }
        defer { if line.isEmpty { open -= 1 } else { line.removeFirst().resume() } }

        var config = WebPage.Configuration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(source: Self.silence, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let page = WebPage(configuration: config)
        page.customUserAgent = HTTPClient.userAgent
        page.load(URLRequest(url: url))
        defer { page.stopLoading() }

        let start = ContinuousClock.now, end = start + timeout
        var last: String?, same = 0, isSecondTry = false
        while ContinuousClock.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            let now = try? await page.callJavaScript(script) as? String
            // Text comes before pictures, and videos last: the answer has to hold still for a moment.
            same = now != nil && now == last ? same + 1 : 0
            if same == 3 { return now }
            last = now ?? last
            // Now and then a page gets stuck on the way. Asking again settles it.
            if last == nil, !isSecondTry, ContinuousClock.now - start > timeout / 2 { isSecondTry = true; page.load(URLRequest(url: url)) }
        }
        return last
    }
}
