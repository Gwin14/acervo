import AcervoDesign
import AcervoKit
import SwiftUI
import WebKit

enum Embed: Hashable {
    case youtube(String), vimeo(String)
    init?(_ reference: String) {
        let parts = reference.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] { case "youtube": self = .youtube(parts[1]); case "vimeo": self = .vimeo(parts[1]); default: return nil }
    }
}

/// Drives a web player from native controls.
@Observable
final class VideoRemote {
    var isPlaying = false
    var isBuffering = true
    var time = 0.0
    var total = 0.0
    var rate = 1.0
    var hasCaptions = false
    var failure: String?
    @ObservationIgnored weak var web: WKWebView?

    func toggle() { run(isPlaying ? "p.pauseVideo()" : "p.playVideo()"); isPlaying.toggle() }
    func seek(to t: Double) {
        let t = min(max(0, t), max(total - 1, 0))
        time = t
        run("p.seekTo(\(t), true)")
    }
    func skip(_ s: Double) { seek(to: time + s) }
    func setRate(_ r: Double) { rate = r; run("p.setPlaybackRate(\(r))") }
    func toggleCaptions() { hasCaptions.toggle(); isBuffering = true; run("build(\(time), \(hasCaptions ? 1 : 0), 0)") }
    /// Scripts sent by the app count as a user gesture, which full screen requires.
    func fillScreen() { run("(f => (f.requestFullscreen || f.webkitRequestFullscreen).call(f))(document.querySelector('iframe'))") }

    private func run(_ js: String) { web?.evaluateJavaScript("try{\(js)}catch(e){};0") }

    func receive(_ m: [String: Any]) {
        if let t = m["time"] as? Double, t > 0 || time == 0 { time = t }
        if let t = m["total"] as? Double, t > 0 { total = t }
        if let s = m["state"] as? Int { isPlaying = s == 1 || s == 3; isBuffering = s == 3 || s == -1 }
        if let e = m["error"] as? Int { failure = [101, 150].contains(e) ? String(localized: "O canal só permite assistir no YouTube.") : String(localized: "O vídeo não está disponível."); isBuffering = false }
    }
}

/// Video on top, everything around it native.
struct WatchView: View {
    let embed: Embed
    let title: String
    let author: String
    let text: String
    let url: URL?
    let start: Double
    let duration: Int?
    var itemID: UUID?
    var entry: FeedEntry?
    let onProgress: (Double) -> Void
    @Environment(AppModel.self) private var app
    @State private var remote = VideoRemote()
    @State private var lastReport = 0.0
    @State private var isExpanded = false
    @Environment(\.isCovered) private var isCovered

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                player
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(.black)
                    .continuousCorners(app.router.isCompact ? 0 : Radius.panel)
                VStack(alignment: .leading, spacing: 22) {
                    if case .youtube = embed { VideoTransport(remote: remote, url: url) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.title2.weight(.bold)).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                        if !author.isEmpty { Text(author).font(.body).foregroundStyle(Ink.quiet) }
                    }
                    if let entry { SaveEntryButton(entry: entry).buttonStyle(.glassProminent).tint(Ink.accentFill).font(.subheadline.weight(.medium)) }
                    if !text.isEmpty { description }
                }
                .padding(.horizontal, app.router.isCompact ? 20 : 4)
            }
            .frame(maxWidth: 940)
            .padding(app.router.isCompact ? 0 : 28)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .fadesUnderToolbar()
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle("")
        .inlineTitle()
        .hidesTabBar()
        .toolbar { if !isCovered {
            ToolbarItemGroup(placement: .primaryAction) {
                if let itemID { Button("Perguntar", systemImage: "text.bubble") { app.router.sheet = .ask(itemID) } }
                if let url {
                    ShareLink(item: url)
                    Button("Abrir no site original", systemImage: "safari") { app.openLink(url) }
                }
            }
        } }
        .onAppear { if app.player.isPlaying { app.player.toggle() } }
        .onDisappear { if remote.total > 0 { onProgress(remote.time / remote.total) } }
        .onChange(of: remote.time) { _, t in
            guard remote.total > 0, abs(t - lastReport) > 8 || t / remote.total > 0.98 else { return }
            lastReport = t
            onProgress(t / remote.total)
        }
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(VideoText.linked(text, seeks: duration != nil || remote.total > 0)).font(.body).lineSpacing(4).lineLimit(isExpanded ? nil : 6).textSelection(.enabled).tint(Ink.accent)
                .environment(\.openURL, OpenURLAction { u in
                    if u.scheme == VideoText.scheme, let t = Double(u.absoluteString.dropFirst(VideoText.scheme.count + 1)) { remote.seek(to: t); Haptic.tick.play() } else { app.openLink(u) }
                    return .handled
                })
            if text.count > 320 || text.filter(\.isNewline).count > 5 {
                Button(isExpanded ? "Mostrar menos" : "Mostrar mais") { withAnimation(Motion.settle) { isExpanded.toggle() } }.buttonStyle(.plain).foregroundStyle(Ink.accent).font(.subheadline.weight(.medium))
            }
        }
    }

    @ViewBuilder private var player: some View {
        switch embed {
        case .youtube(let id): YouTubePlayer(videoID: id, start: start > 0.02 && start < 0.95 ? start : 0, remote: remote)
        case .vimeo(let id):
            WebFrame(html: WebFrame.page("<iframe src=\"https://player.vimeo.com/video/\(id)?autoplay=1&dnt=1&playsinline=1&title=0&byline=0&portrait=0\" allow=\"autoplay; fullscreen; picture-in-picture\" allowfullscreen></iframe>"))
        }
    }
}

/// Addresses open, and times such as 12:40 jump to that point.
enum VideoText {
    static let scheme = "acervo-time"

    static func linked(_ text: String, seeks: Bool) -> AttributedString {
        var out = AttributedString(text)
        func mark(_ r: Range<String.Index>, _ url: URL) {
            if let a = AttributedString.Index(r.lowerBound, within: out), let b = AttributedString.Index(r.upperBound, within: out) { out[a..<b].link = url }
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) { if let u = m.url, let r = Range(m.range, in: text) { mark(r, u) } }
        }
        if seeks {
            for m in text.matches(of: /\b(?:(\d{1,2}):)?(\d{1,2}):(\d{2})\b/) {
                let hours = m.1.flatMap { Int($0) } ?? 0, minutes = Int(m.2) ?? 0, seconds = Int(m.3) ?? 0
                if let u = URL(string: "\(scheme):\(hours * 3600 + minutes * 60 + seconds)") { mark(m.range, u) }
            }
        }
        return out
    }
}

struct VideoTransport: View {
    let remote: VideoRemote
    let url: URL?
    @Environment(AppModel.self) private var app
    @State private var scrub: Double?

    var body: some View {
        if let failure = remote.failure {
            HStack(spacing: 14) {
                Text(failure).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                if let url { Button("Abrir no YouTube") { app.openLink(url) }.buttonStyle(.glass) }
            }
        } else {
            VStack(spacing: 6) {
                Slider(value: Binding { scrub ?? remote.time } set: { scrub = $0 }, in: 0...max(remote.total, 1)) { editing in
                    if !editing, let t = scrub { remote.seek(to: t); scrub = nil; Haptic.tick.play() }
                }
                .tint(Ink.accent)
                .disabled(remote.total == 0)
                .accessibilityLabel(Text("Posição"))
                .accessibilityValue(Text(Self.clock(scrub ?? remote.time)))
                HStack {
                    Text(Self.clock(scrub ?? remote.time))
                    Spacer()
                    Text(remote.total > 0 ? "-" + Self.clock(remote.total - (scrub ?? remote.time)) : "")
                }
                .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Ink.quiet)
                HStack(spacing: 0) {
                    Menu {
                        Picker("Velocidade", selection: Binding { remote.rate } set: { remote.setRate($0) }) {
                            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
                        }
                    } label: { Text(verbatim: "\(remote.rate.formatted())×").font(.body.weight(.semibold)).monospacedDigit().frame(width: 52, height: 44).contentShape(.rect) }
                    .menuIndicator(.hidden).buttonStyle(.plain)
                    .accessibilityLabel(Text("Velocidade"))
                    Spacer()
                    control("Voltar 10 segundos", "gobackward.10", .title2) { remote.skip(-10) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Spacer()
                    Button { remote.toggle(); Haptic.tick.play() } label: {
                        ZStack {
                            Image(systemName: remote.isPlaying ? "pause.fill" : "play.fill").font(.title2).contentTransition(.symbolEffect(.replace)).opacity(remote.isBuffering ? 0 : 1)
                            if remote.isBuffering { ProgressView().controlSize(.small).tint(.white) }
                        }
                        .foregroundStyle(.white).frame(width: 60, height: 60).background(Ink.accentFill, in: .circle)
                    }
                    .buttonStyle(PressStyle())
                    .keyboardShortcut(.space, modifiers: [])
                    .accessibilityLabel(remote.isPlaying ? Text("Pausar") : Text("Tocar"))
                    Spacer()
                    control("Avançar 10 segundos", "goforward.10", .title2) { remote.skip(10) }.keyboardShortcut(.rightArrow, modifiers: [])
                    Spacer()
                    Menu {
                        Toggle("Legendas", systemImage: "captions.bubble", isOn: Binding { remote.hasCaptions } set: { _ in remote.toggleCaptions() })
                        Button("Tela cheia", systemImage: "arrow.up.left.and.arrow.down.right") { remote.fillScreen() }
                    } label: { Image(systemName: "ellipsis").font(.title3).frame(width: 52, height: 44).contentShape(.rect) }
                    .menuIndicator(.hidden).buttonStyle(.plain)
                    .accessibilityLabel(Text("Mais opções"))
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func control(_ name: LocalizedStringKey, _ symbol: String, _ font: Font, _ action: @escaping () -> Void) -> some View {
        Button { action(); Haptic.tick.play() } label: { Image(systemName: symbol).font(font).frame(width: 52, height: 52).contentShape(.rect) }
            .buttonStyle(PressStyle()).accessibilityLabel(Text(name)).help(Text(name))
    }

    static func clock(_ t: Double) -> String {
        let s = Int(max(0, t.isFinite ? t : 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// A video inside an article: a still until someone asks for it.
struct InlineVideo: View {
    let videoID: String
    let url: URL
    @State private var remote: VideoRemote?

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                if let remote { YouTubePlayer(videoID: videoID, start: 0, remote: remote) } else {
                    Button { remote = VideoRemote() } label: {
                        AsyncImage(url: YouTube.fallbackThumbnail(videoID)) { $0.resizable().scaledToFill() } placeholder: { Color.black }
                            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                            .overlay { Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).frame(width: 60, height: 60).background(Ink.accentFill, in: .circle) }
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(Text("Assistir ao vídeo"))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .continuousCorners(Radius.well)
            if let remote { VideoTransport(remote: remote, url: url) }
        }
    }
}

/// YouTube through its official player. Its own controls stay off, the native ones sit below the picture.
struct YouTubePlayer: View {
    let videoID: String
    /// Fraction already watched.
    let start: Double
    let remote: VideoRemote

    var body: some View {
        let id = videoID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        WebFrame(html: WebFrame.page("""
        <div id="h"></div><script>
        var p;
        function post(o){ window.webkit.messageHandlers.acervo.postMessage(o) }
        function build(at, cc, part){
          if(p&&p.destroy) p.destroy();
          document.getElementById('h').innerHTML='<div id="p"></div>';
          p = new YT.Player('p',{videoId:'\(id)',width:'100%',height:'100%',
            playerVars:{autoplay:1,controls:0,disablekb:1,fs:0,playsinline:1,rel:0,iv_load_policy:3,cc_load_policy:cc,start:Math.floor(at),origin:'https://br.dev.fabiosantos.acervo'},
            events:{onReady(e){ const d=e.target.getDuration(); post({total:d}); if(part>0&&d>0) e.target.seekTo(part*d,true); e.target.playVideo() },
                    onStateChange(e){ post({state:e.data,total:p.getDuration()}) },
                    onError(e){ post({error:e.data}) }}});
        }
        function onYouTubeIframeAPIReady(){ build(0, 0, \(start)) }
        setInterval(()=>{ if(p&&p.getPlayerState&&p.getPlayerState()===1){ post({time:p.getCurrentTime(),total:p.getDuration()}) } },500);
        </script><script src="https://www.youtube.com/iframe_api"></script>
        """), remote: remote)
    }
}

#if os(iOS)
private typealias PlatformRepresentable = UIViewRepresentable
#else
private typealias PlatformRepresentable = NSViewRepresentable
#endif

/// A bare web surface used only for third party players.
struct WebFrame: PlatformRepresentable {
    let html: String
    var remote: VideoRemote?

    static func page(_ body: String) -> String {
        """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe,#h,#p{position:absolute;inset:0;width:100%;height:100%;border:0}</style></head><body>\(body)</body></html>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let remote: VideoRemote?
        var loaded = ""
        init(_ r: VideoRemote?) { remote = r }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if let b = m.body as? [String: Any] { remote?.receive(b) } }

        /// Links inside the player leave for the browser instead of replacing the video.
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url { AppModel.shared.openLink(u) }
            return nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(remote) }

    private func make(_ context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.userContentController.add(context.coordinator, name: "acervo")
        c.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS)
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        #endif
        c.preferences.isElementFullscreenEnabled = true
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        remote?.web = v
        #if os(iOS)
        v.isOpaque = false
        v.backgroundColor = .black
        v.scrollView.isScrollEnabled = false
        #else
        v.setValue(false, forKey: "drawsBackground")
        #endif
        return v
    }

    private func update(_ v: WKWebView, _ context: Context) {
        guard context.coordinator.loaded.isEmpty else { return }
        context.coordinator.loaded = html
        v.loadHTMLString(html, baseURL: URL(string: "https://br.dev.fabiosantos.acervo"))
    }

    private static func tearDown(_ v: WKWebView) {
        v.configuration.userContentController.removeAllScriptMessageHandlers()
        v.loadHTMLString("", baseURL: nil)
    }

    #if os(iOS)
    func makeUIView(context: Context) -> WKWebView { make(context) }
    func updateUIView(_ v: WKWebView, context: Context) { update(v, context) }
    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) { tearDown(v) }
    #else
    func makeNSView(context: Context) -> WKWebView { make(context) }
    func updateNSView(_ v: WKWebView, context: Context) { update(v, context) }
    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) { tearDown(v) }
    #endif
}
