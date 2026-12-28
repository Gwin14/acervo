import AcervoDesign
import AcervoKit
import SwiftUI

/// Things to put on the shelf during the first minute, so the library never starts empty.
@Observable
final class Starters {
    struct Pick: Identifiable { let id: UUID; let url: URL; var card: CardModel }
    var picks: [Pick]
    var chosen: [UUID] = []

    private static let seeds: [(ItemKind, String, String, String)] = [
        (.music, "Clube da Esquina", "Milton Nascimento, Lô Borges", "https://music.apple.com/br/album/clube-da-esquina/1473446573"),
        (.book, "O Hobbit", "J.R.R. Tolkien", "https://openlibrary.org/works/OL27482W/The_Hobbit"),
        (.movie, "Cidade de Deus", "Fernando Meirelles", "https://letterboxd.com/film/city-of-god/"),
        (.video, "But what is a neural network?", "3Blue1Brown", "https://www.youtube.com/watch?v=aircAruvnKk"),
        (.article, "Biblioteca de Alexandria", "Wikipédia", "https://pt.wikipedia.org/wiki/Biblioteca_de_Alexandria"),
        (.game, "Hades II", "Supergiant Games", "https://store.steampowered.com/app/1145350/Hades_II/"),
        (.code, "swift", "swiftlang", "https://github.com/swiftlang/swift"),
        (.podcast, "99% Invisible", "Roman Mars", "https://podcasts.apple.com/us/podcast/99-invisible/id394775318"),
        (.product, "AirPods Pro", "Apple", "https://www.apple.com/airpods-pro/"),
    ]

    init() {
        picks = Self.seeds.map { k, t, s, u in
            let id = UUID()
            return Pick(id: id, url: URL(string: u)!, card: CardModel(id: id, kind: k, title: t, subtitle: s))
        }
    }

    /// Real covers replace the drawn ones as they arrive.
    func load() async {
        await withTaskGroup(of: (UUID, LinkMetadata, Bool, Double).self) { group in
            for p in picks {
                group.addTask {
                    let m = await MetadataService.shared.fetch(p.url, allowRendering: false)
                    var ok = false, aspect = m.coverAspect ?? 0
                    if let c = m.coverURL, let data = await MetadataService.shared.image(at: c), let s = CoverStore.save(data, for: p.id, maxPixel: 700) { ok = true; aspect = s.aspect }
                    return (p.id, m, ok, aspect)
                }
            }
            for await (id, m, ok, aspect) in group {
                guard ok, let i = picks.firstIndex(where: { $0.id == id }) else { continue }
                var card = picks[i].card
                card.hasCover = true
                card.aspect = aspect
                card.meta = m.meta
                card.excerpt = m.excerpt ?? ""
                withAnimation(Motion.settle) { picks[i].card = card }
            }
        }
    }

    func clean() { for p in picks { CoverStore.remove(p.id) } }
}

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Step.welcome
    @State private var starters = Starters()
    @State private var goesBack = false

    @State private var restore = Restore()

    /// `restore` is a side door from the first step, for people who already have a library.
    enum Step: Int, CaseIterable { case welcome, pick, capture, sync, card, restore }

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width > 700
            VStack(spacing: 0) {
                HStack {
                    if step != .welcome { Button("Voltar", systemImage: "chevron.left") { step == .restore ? go(to: .welcome, back: true) : move(-1) }.labelStyle(.iconOnly).font(.title3.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    Spacer()
                    if step != .card, step != .restore { Button("Pular") { finish() }.frame(minWidth: 44, minHeight: 44).foregroundStyle(Ink.quiet) }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .frame(height: 52)

                ZStack {
                    Group {
                        switch step {
                        case .welcome: WelcomeStep()
                        case .pick: PickStep(starters: starters, wide: wide)
                        case .capture: CaptureStep()
                        case .sync: SyncStep()
                        case .restore: RestoreStep(restore: restore)
                        case .card: CardStep(kinds: app.library.allItems().map(\.kind) + starters.picks.filter { starters.chosen.contains($0.id) }.map(\.card.kind))
                        }
                    }
                    .compositingGroup()
                    .id(step)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: goesBack ? .leading : .trailing).combined(with: .opacity), removal: .move(edge: goesBack ? .trailing : .leading).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                // Above the main button, so that one never moves.
                if let other {
                    Button { other.act() } label: { Text(other.title).font(.headline).frame(maxWidth: 360, minHeight: 28) }
                        .buttonStyle(.glass).controlSize(.large)
                        .padding(.horizontal, 24)
                        .transition(.opacity)
                        .accessibilityIdentifier("onboardingOther")
                }
                Button(action: next) { Text(button).font(.headline).frame(maxWidth: 360, minHeight: 28).contentTransition(.opacity) }
                    .buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .padding(.bottom, wide ? 28 : 14)
                    .accessibilityIdentifier("onboardingNext")
            }
        }
        .background(Ink.desk.ignoresSafeArea())
        .task { await starters.load() }
        #if DEBUG
        .task { if ProcessInfo.processInfo.environment["ACERVO_HOMECOMING_AFTER"] != nil { try? await Task.sleep(for: .seconds(3)); go(to: .restore) } }
        #endif
    }

    private var button: LocalizedStringKey {
        switch step {
        case .welcome: "Começar"
        case .pick: starters.chosen.isEmpty ? "Continuar sem escolher" : "Continuar com \(starters.chosen.count)"
        case .capture, .sync: "Continuar"
        case .card: "Abrir minha biblioteca"
        case .restore: restore.isFound ? "Abrir minha biblioteca" : restore.isSearching ? "Abrir enquanto chega" : "Tentar de novo"
        }
    }

    private var other: (title: LocalizedStringKey, act: () -> Void)? {
        switch step {
        case .welcome: ("Já uso em outro aparelho", { go(to: .restore) })
        case .restore where !restore.isFound && !restore.isSearching: ("Começar do zero", { go(to: .pick) })
        default: nil
        }
    }

    private func next() {
        switch step {
        case .card: finish()
        case .restore: if restore.isFound || restore.isSearching { finish() } else { restore.begin(app) }
        default: move(1)
        }
    }

    private func move(_ d: Int) {
        if let next = Step(rawValue: step.rawValue + d) { go(to: next, back: d < 0) }
    }

    private func go(to next: Step, back: Bool = false) {
        goesBack = back
        Haptic.tick.play()
        withAnimation(.spring(duration: 0.45, bounce: 0)) { step = next }
    }

    private func finish() {
        for id in starters.chosen.reversed() { if let p = starters.picks.first(where: { $0.id == id }) { app.library.save(Capture(url: p.url, title: p.card.title)) } }
        starters.clean()
        withAnimation(.easeOut(duration: 0.35)) { app.preferences.hasOnboarded = true }
        if !starters.chosen.isEmpty { Haptic.success.play() }
    }
}

/// Title and one sentence, the same on every step.
private struct Heading: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.largeTitle.weight(.bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineSpacing(2)
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, 28)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Objects drop onto the desk one after the other.
private struct WelcomeStep: View {
    private static let cards: [CardModel] = [
        CardModel(id: id(1), kind: .article, title: "A cidade que guardava todos os livros do mundo", subtitle: "Revista", excerpt: "Navios que paravam no porto deixavam seus rolos para cópia.", palette: [HexColor("#E8E6DF")!]),
        CardModel(id: id(2), kind: .movie, title: "Noite Americana", subtitle: "1973", palette: [HexColor("#24506B")!, HexColor("#E3C16F")!]),
        CardModel(id: id(3), kind: .book, title: "Grande Sertão", subtitle: "Guimarães Rosa", palette: [HexColor("#A6452F")!, HexColor("#F0D9A8")!]),
        CardModel(id: id(4), kind: .note, title: "", body: "Comprar tinta para a sala. Testar o verde antes."),
        CardModel(id: id(5), kind: .music, title: "Samba Esquema Novo", subtitle: "Jorge Ben", palette: [HexColor("#D9932F")!, HexColor("#E9E3D0")!]),
    ]
    private static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000010\(n)")! }

    var body: some View {
        VStack(spacing: 20) {
            Tabletop { side, landed, stamped, i in
                let card = Self.cards[i]
                ObjectView(card, width: side * [0.34, 0.28, 0.30, 0.30, 0.40][i], openness: card.kind == .music && landed ? 0.55 : 0, isPlaying: card.kind == .music && stamped)
            }
            Heading(title: "Guarde o que vale a pena", text: "Discos, livros, filmes, leituras e ideias em uma estante só sua. Cada coisa com a cara que ela tem.")
                .padding(.bottom, 18)
        }
    }
}

/// Five places on the desk. Things land one after the other, then the stamp.
private struct Tabletop<Piece: View>: View {
    var count = 5
    var isDone = true
    @ViewBuilder let piece: (_ side: CGFloat, _ landed: Bool, _ stamped: Bool, _ index: Int) -> Piece
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = 0
    @State private var stamped = false

    private struct Place { var x, y, angle: Double }
    private let places = [Place(x: 0.20, y: 0.24, angle: -8), Place(x: 0.80, y: 0.27, angle: 7), Place(x: 0.27, y: 0.71, angle: 5), Place(x: 0.80, y: 0.76, angle: -6), Place(x: 0.52, y: 0.49, angle: -2)]

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height * 0.96, 620)
            ZStack {
                ForEach(0..<min(count, places.count), id: \.self) { i in
                    let p = places[i], down = landed > i
                    piece(side, down, stamped, i)
                        .compositingGroup()
                        .rotationEffect(.degrees(down ? p.angle : p.angle * 2.4))
                        .scaleEffect(down ? 1 : 1.22)
                        .offset(y: down || reduceMotion ? 0 : -34)
                        .opacity(down ? 1 : 0)
                        .position(x: g.size.width / 2 + (p.x - 0.5) * side, y: g.size.height / 2 + (p.y - 0.5) * side)
                }
                if stamped { StampLanding(diameter: side * 0.24) { Haptic.stamp.play() }.position(x: g.size.width / 2 + side * 0.27, y: g.size.height / 2 + side * 0.06) }
            }
        }
        .accessibilityHidden(true)
        .task(id: [count, isDone ? 1 : 0]) {
            guard !stamped else { return }
            if landed == 0 { try? await Task.sleep(for: .milliseconds(260)) }
            while landed < min(count, places.count), !Task.isCancelled {
                withAnimation(.spring(duration: 0.42, bounce: 0.18)) { landed += 1 }
                if landed > 1 { Haptic.soft.play() }
                try? await Task.sleep(for: .milliseconds(170))
            }
            guard isDone, !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { stamped = true }
        }
    }
}

/// Everything saved on another device, landing here.
@Observable
final class Restore {
    private(set) var result: CloudSync.Homecoming?
    private(set) var arrived = 0
    private(set) var pile: [CardModel] = []
    @ObservationIgnored private var work: Task<Void, Never>?

    var isSearching: Bool { result == nil }
    var isFound: Bool { if case .found = result { true } else { false } }

    func begin(_ app: AppModel) {
        guard work == nil, !isFound else { return }
        withAnimation(Motion.settle) { result = nil }
        work = Task {
            let watch = Task {
                while !Task.isCancelled { look(app); try? await Task.sleep(for: .milliseconds(400)) }
            }
            let answer = await search(app)
            watch.cancel()
            look(app)
            withAnimation(Motion.settle) { result = answer }
            if isFound { Haptic.success.play() }
            work = nil
        }
    }

    private func search(_ app: AppModel) async -> CloudSync.Homecoming {
        #if DEBUG
        if let staged = await Demo.homecoming(app) { return staged }
        #endif
        return await app.sync.bringEverything()
    }

    /// Five things for the desk, of different kinds while there are any.
    private func look(_ app: AppModel) {
        let n = app.library.itemCount
        guard n != arrived || pile.isEmpty else { return }
        withAnimation(Motion.settle) { arrived = n }
        guard pile.count < 5 else { return }
        let items = app.library.allItems().filter { i in !pile.contains { $0.id == i.id } }
        for different in [true, false] {
            for i in items where pile.count < 5 && !pile.contains(where: { $0.id == i.id || (different && $0.kind == i.kind) }) { pile.append(CardModel(i)) }
        }
    }
}

private struct RestoreStep: View {
    let restore: Restore
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                if restore.pile.isEmpty || !(restore.isSearching || restore.isFound) {
                    Devices()
                        .symbolEffect(.pulse, options: .repeating, isActive: restore.isSearching)
                        .frame(maxHeight: .infinity)
                } else {
                    Tabletop(count: restore.pile.count, isDone: restore.isFound) { side, _, _, i in ObjectThumb(restore.pile[i], side: side * 0.35) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Heading(title: title, text: "\(text)")
                .contentTransition(.opacity)
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(count).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).contentTransition(.numericText(value: Double(restore.arrived)))
            }
            .opacity(restore.isSearching ? 1 : 0)
            .accessibilityHidden(!restore.isSearching)
            .padding(.bottom, 12)
        }
        .task { restore.begin(app) }
        // Back from Settings with iCloud turned on: look again without being asked.
        .onChange(of: phase) { _, now in if now == .active, !restore.isSearching { restore.begin(app) } }
    }

    private var count: String {
        switch restore.arrived {
        case 0: String(localized: "Procurando no iCloud")
        case 1: String(localized: "1 item até agora")
        default: String(localized: "\(restore.arrived) itens até agora")
        }
    }

    private var title: LocalizedStringKey {
        switch restore.result {
        case nil: "Trazendo suas coisas"
        case .found: "Está tudo aqui"
        case .nothing: "Ainda não há nada no seu iCloud"
        case .unavailable: "Não deu para acessar o iCloud"
        case .failed: "Não deu para buscar agora"
        }
    }

    private var text: String {
        switch restore.result {
        case nil: return String(localized: "Tudo o que você guardou nos outros aparelhos vem pelo iCloud. Uma biblioteca grande pode levar alguns minutos.")
        case .found(let items, let shelves):
            let i = items == 1 ? String(localized: "1 item") : String(localized: "\(items) itens")
            let s = shelves == 1 ? String(localized: "1 coleção") : String(localized: "\(shelves) coleções")
            let what = items == 0 && shelves == 0 ? String(localized: "Suas fontes vieram do iCloud.") : shelves == 0 ? String(localized: "\(i) do seu iCloud.") : String(localized: "\(i) e \(s) do seu iCloud.")
            return what + " " + String(localized: "As capas que faltarem aparecem em instantes.")
        case .nothing: return String(localized: "No outro aparelho, abra o Acervo e veja em Ajustes se a sincronização está ligada. Os dois precisam usar a mesma conta do iCloud.")
        case .unavailable(let why), .failed(let why): return why
        }
    }
}

/// The three places the library lives in.
private struct Devices: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            device("macbook", 92); device("ipad.landscape", 62); device("iphone", 46)
        }
        .foregroundStyle(Ink.accent)
        .accessibilityHidden(true)
    }

    private func device(_ s: String, _ size: CGFloat) -> some View { Image(systemName: s).font(.system(size: size, weight: .ultraLight)) }
}

private struct PickStep: View {
    @Bindable var starters: Starters
    let wide: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                Heading(title: "Coloque as primeiras peças", text: "Toque no que você guardaria. Depois é só apagar o que não quiser.")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: wide ? 28 : 16, alignment: .bottom), count: 3), spacing: wide ? 34 : 24) {
                    ForEach(starters.picks) { p in
                        let isOn = starters.chosen.contains(p.id)
                        Button {
                            if isOn { starters.chosen.removeAll { $0 == p.id }; Haptic.tick.play() } else { starters.chosen.append(p.id) }
                        } label: {
                            VStack(spacing: 8) {
                                ObjectThumb(p.card, side: wide ? 148 : 98)
                                    .overlay { if isOn { StampLanding(diameter: wide ? 88 : 62) { Haptic.stamp.play() } } }
                                Text(p.card.title).font(.caption).foregroundStyle(isOn ? .primary : .secondary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(Text("\(p.card.kind.title), \(p.card.title)"))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, 20)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct CaptureStep: View {
    @State private var phase = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            demo.frame(height: 280).accessibilityHidden(true)
            #if os(macOS)
            Heading(title: "Guarde sem sair do que está fazendo", text: "Arraste um link até o ícone na barra de menus, ou pressione Control Option A em qualquer app. No Safari, use o botão do Acervo.")
            #else
            Heading(title: "Guarde de qualquer app", text: "Toque em Compartilhar e escolha Acervo. Pronto, já está guardado. Se ele não aparecer, vá em Mais e ligue o Acervo na lista.")
            #endif
            Spacer(minLength: 0)
        }
        .task {
            while !Task.isCancelled {
                withAnimation(Motion.settle) { phase = 0 }
                try? await Task.sleep(for: .seconds(1.1))
                withAnimation(Motion.settle) { phase = 1 }
                try? await Task.sleep(for: .seconds(1))
                withAnimation(Motion.lively) { phase = 2 }
                try? await Task.sleep(for: .seconds(2.6))
                if reduceMotion { return }
            }
        }
    }

    private var demo: some View {
        ZStack {
            // A plain page, then the share row, then the object it became.
            RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Ink.panel).frame(width: 230, height: 270)
                .overlay(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(light: "#A6452F", dark: "#A6452F")).frame(height: 96)
                        ForEach([1, 0.92, 0.97, 0.6], id: \.self) { w in Capsule().fill(.primary.opacity(0.12)).frame(width: 198 * w, height: 9) }
                    }
                    .padding(16)
                }
                .scaleEffect(phase == 2 ? 0.92 : 1).opacity(phase == 2 ? 0.35 : 1)
            HStack(spacing: 14) {
                ForEach(["message.fill", "envelope.fill"], id: \.self) { s in RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.primary.opacity(0.1)).frame(width: 50, height: 50).overlay(Image(systemName: s).foregroundStyle(Ink.quiet)) }
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Ink.accentFill).frame(width: 50, height: 50).overlay(Image(systemName: "books.vertical.fill").foregroundStyle(.white)).scaleEffect(phase == 1 ? 1.08 : 1)
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: Radius.panel))
            .offset(y: phase == 1 ? 96 : 170).opacity(phase == 1 ? 1 : 0)
            if phase == 2 {
                ObjectView(CardModel(id: UUID(uuidString: "00000000-0000-0000-0000-000000000103")!, kind: .book, title: "Grande Sertão", subtitle: "Guimarães Rosa", palette: [HexColor("#A6452F")!, HexColor("#F0D9A8")!]), width: 142)
                    .overlay { StampLanding(diameter: 96) }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
        }
    }
}

private struct SyncStep: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var sync = app.sync
        VStack(spacing: 30) {
            Spacer(minLength: 0)
            Devices()
            Heading(title: "Uma biblioteca em todos os aparelhos", text: "Seus itens ficam no seu iCloud. Tudo abre sem internet.")
            VStack(spacing: 0) {
                ForEach(SyncMode.allCases) { m in
                    Button { sync.mode = m; Haptic.tick.play() } label: {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title).font(.body.weight(.medium))
                                Text(m.detail).font(.subheadline).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: sync.mode == m ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(sync.mode == m ? Ink.accent : Ink.hairline).contentTransition(.symbolEffect(.replace))
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sync.mode == m ? .isSelected : [])
                    if m != SyncMode.allCases.last { Divider().padding(.leading, 18) }
                }
            }
            .background(Ink.panel, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .frame(maxWidth: 440)
            .padding(.horizontal, 20)
            Spacer(minLength: 0)
        }
    }
}

private struct CardStep: View {
    let kinds: [ItemKind]
    @Environment(AppModel.self) private var app
    @State private var stamps = 0
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var p = app.preferences
        ScrollView {
            VStack(spacing: 30) {
                ReaderCard(name: p.ownerName, since: p.memberSince, kinds: kinds, stamped: false)
                    .overlay(alignment: .bottomTrailing) { if stamps > 0 { StampLanding(date: p.memberSince, label: String(localized: "Leitor"), diameter: 88, isSeal: false) { Haptic.stamp.play() }.id(stamps).padding(14) } }
                    .frame(maxWidth: 400)
                    .padding(.horizontal, 24)
                Heading(title: "Sua carteirinha", text: "Coloque seu nome. Os carimbos aparecem conforme a biblioteca cresce.")
                TextField("Seu nome", text: $p.ownerName)
                    .textFieldStyle(.plain).focused($focused).submitLabel(.done).textContentType(.name)
                    .multilineTextAlignment(.center).font(.title3)
                    .padding(14).frame(maxWidth: 360)
                    .background(Ink.panel, in: Capsule())
                    .padding(.horizontal, 24)
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { try? await Task.sleep(for: .milliseconds(600)); stamps = 1 }
    }
}
