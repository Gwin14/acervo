import AcervoDesign
import AcervoKit
import SwiftUI

/// The offer. It opens on what the person was trying to do, and closes on it once unlocked.
struct PaywallView: View {
    let feature: ProFeature
    var onUnlock: () -> Void = {}
    /// The sheet goes on to something else once unlocked, so it does not close itself.
    var staysOpen = false

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice = Pro.Period.yearly
    @State private var isWorking = false
    @State private var note: String?
    @State private var hasUnlocked = false

    /// Also true for someone who already has Pro, or whose purchase was approved while the offer was open.
    private var isUnlocked: Bool { hasUnlocked || app.pro.isActive }

    var body: some View {
        NavigationStack {
            Group { if isUnlocked { ProWelcome(feature: feature) { if !staysOpen { dismiss() }; onUnlock() }.transition(.opacity) } else { offer.transition(.opacity) } }
                .background(Ink.desk.ignoresSafeArea())
                .inlineTitle()
                .toolbar { if !isUnlocked { ToolbarItem(placement: .cancellationAction) { Button("Fechar", systemImage: "xmark") { dismiss() } } } }
        }
        #if os(macOS)
        .frame(width: 520, height: 720)
        #else
        .presentationDetents([.large])
        #endif
        .interactiveDismissDisabled(isWorking)
        .task { if app.pro.plans.isEmpty { await app.pro.load() } }
    }

    // MARK: Offer

    private var offer: some View {
        ScrollView {
            VStack(spacing: 22) {
                Keepsakes().frame(height: 178).padding(.top, 4)
                VStack(spacing: 8) {
                    Text(title).font(.title.weight(.bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text(text).foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineSpacing(2)
                }
                .fixedSize(horizontal: false, vertical: true)
                plans
                benefits
                Text("Guardar, ler, ouvir, buscar e sincronizar continua grátis e sem limite. Se um dia você sair do Pro, tudo o que criou continua seu.")
                    .font(.footnote).foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                links
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { action }
    }

    private var title: LocalizedStringKey {
        switch feature {
        case .library: "Mais espaço para o que você guarda"
        case .collections: "Abra mais uma estante"
        case .smart: "Estantes que se arrumam sozinhas"
        case .sharing: "Monte uma estante a dois"
        case .feeds: "Siga tudo o que você gosta"
        case .ask: "Continue a conversa"
        }
    }

    private var text: LocalizedStringKey {
        switch feature {
        case .library: "O Acervo Pro tira os limites de coleções, feeds e perguntas."
        case .collections: "Suas \(Access.freeCollections) coleções grátis já estão em uso. No Pro, crie quantas quiser."
        case .smart: "Você escolhe as regras, e os itens entram e saem por conta própria."
        case .sharing: "Convide alguém para guardar junto com você. Quem recebe o convite não paga nada."
        case .feeds: "Você já segue \(Access.freeFeeds) feeds grátis. No Pro, siga quantos quiser."
        case .ask: "Suas \(Access.freeQuestions) perguntas grátis deste mês já foram. Elas voltam no mês que vem, ou agora com o Pro."
        }
    }

    // MARK: Benefits

    private struct Benefit: Identifiable { let id: ProFeature; let symbol: String; let text: LocalizedStringKey }

    private var benefits: some View {
        var list = [
            Benefit(id: .collections, symbol: "square.stack", text: "Quantas coleções você quiser"),
            Benefit(id: .smart, symbol: "gearshape.2", text: "Coleções inteligentes, montadas por regras"),
            Benefit(id: .sharing, symbol: "person.2", text: "Coleções compartilhadas pelo iCloud"),
            Benefit(id: .feeds, symbol: "dot.radiowaves.up.forward", text: "Quantos feeds e podcasts você quiser seguir"),
        ]
        // Only offered where the device can answer.
        if Intelligence.availability != .unsupported { list.append(Benefit(id: .ask, symbol: "text.bubble", text: "Perguntas sem limite sobre o que você guardou")) }
        if let i = list.firstIndex(where: { $0.id == feature }) { list.insert(list.remove(at: i), at: 0) }
        return VStack(alignment: .leading, spacing: 13) {
            ForEach(list) { b in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: b.symbol).foregroundStyle(Ink.accent).frame(width: 26).accessibilityHidden(true)
                    Text(b.text).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(18)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }

    // MARK: Plans

    @ViewBuilder private var plans: some View {
        if app.pro.plans.isEmpty {
            if app.pro.loadFailed {
                VStack(spacing: 12) {
                    Text("Os preços não carregaram. Confira a conexão.").foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
                    Button("Tentar de novo") { Task { await app.pro.load() } }.buttonStyle(.glass)
                }
                .frame(minHeight: 116)
            } else { ProgressView().frame(height: 116) }
        } else {
            let list = [Pro.Period.monthly, .yearly, .lifetime].compactMap(app.pro.plan)
            let layout = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
            layout { ForEach(list) { PlanCard(plan: $0, isOn: $0.period == selected?.period) { p in withAnimation(Motion.quick) { choice = p }; Haptic.tick.play() } } }
        }
    }

    private var selected: Pro.Plan? { app.pro.plan(choice) ?? app.pro.plans.first }

    // MARK: Action

    private var action: some View {
        VStack(spacing: 9) {
            Button(action: buy) {
                ZStack {
                    Text(button).opacity(isWorking ? 0 : 1).contentTransition(.opacity)
                    if isWorking { ProgressView().controlSize(.small).tint(.white) }
                }
                .font(.headline).frame(maxWidth: 440, minHeight: 28)
            }
            .buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
            .disabled(selected == nil || isWorking)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("paywallBuy")
            // What went wrong never hides what the plan costs.
            VStack(spacing: 5) {
                if let note { Text(note).foregroundStyle(.primary).fontWeight(.medium).transition(.opacity) }
                Text(terms).foregroundStyle(Ink.quiet).contentTransition(.opacity)
            }
            .font(.footnote).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background { Rectangle().fill(Ink.desk).ignoresSafeArea().overlay(alignment: .top) { Rectangle().fill(Ink.hairline).frame(height: 0.7) } }
    }

    private var button: LocalizedStringKey {
        guard let p = selected else { return "Carregando" }
        if let d = p.trialDays { return "Começar \(d) dias grátis" }
        return p.period == .lifetime ? "Comprar uma vez" : "Assinar o Pro"
    }

    private var terms: String {
        guard let p = selected else { return " " }
        switch p.period {
        case .monthly: return String(localized: "\(p.price) por mês. Cancele quando quiser.")
        case .lifetime: return String(localized: "\(p.price), uma vez só. Sem assinatura.")
        case .yearly:
            if let d = p.trialDays { return String(localized: "\(d) dias grátis, depois \(p.price) por ano. Cancele quando quiser.") }
            return String(localized: "\(p.price) por ano. Cancele quando quiser.")
        }
    }

    private var links: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            Button("Restaurar compras", action: restore).disabled(isWorking)
            Button("Termos") { app.openLink(Pro.terms) }
            Button("Privacidade") { app.openLink(AppInfo.privacy) }
        }
        .buttonStyle(.plain).font(.footnote.weight(.medium)).foregroundStyle(Ink.accent)
    }

    private func buy() {
        guard let plan = selected, !isWorking else { return }
        run { await app.pro.buy(plan) }
    }

    private func restore() { run { await app.pro.restore() } }

    private func run(_ work: @escaping () async -> Pro.Outcome) {
        isWorking = true
        note = nil
        Task {
            let outcome = await work()
            isWorking = false
            withAnimation(Motion.settle) {
                switch outcome {
                case .unlocked: hasUnlocked = true
                case .cancelled: break
                case .pending: note = String(localized: "A compra espera aprovação. O Pro abre assim que ela for confirmada.")
                case .nothingToRestore: note = String(localized: "Não encontramos uma compra nesta conta da App Store.")
                case .failed(let why): note = why; Haptic.warning.play()
                }
            }
        }
    }
}

private struct PlanCard: View {
    let plan: Pro.Plan
    let isOn: Bool
    let choose: (Pro.Period) -> Void

    var body: some View {
        Button { choose(plan.period) } label: {
            VStack(spacing: 0) {
                if let s = plan.saving {
                    Text("Economize \(s)%").font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 24).background(Ink.accentFill)
                }
                VStack(spacing: 5) {
                    Text(name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(plan.price).font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(detail).font(.caption).foregroundStyle(Ink.quiet).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8).padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 92)
            }
            .background(Ink.panel)
            .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(isOn ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.hairline), lineWidth: isOn ? 2.5 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private var name: LocalizedStringKey { switch plan.period { case .monthly: "Mensal"; case .yearly: "Anual"; case .lifetime: "Vitalício" } }
    private var detail: String {
        switch plan.period {
        case .monthly: String(localized: "por mês")
        case .yearly: plan.perMonth.map { String(localized: "\($0) por mês") } ?? String(localized: "por ano")
        case .lifetime: String(localized: "uma vez só")
        }
    }
}

/// Five of the person's own things land side by side, then the Pro stamp.
struct Keepsakes: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cards: [CardModel] = []
    @State private var landed = 0
    @State private var stamped = false

    private struct Place { var x, y, angle, depth: Double }
    private let places = [Place(x: -0.33, y: 4, angle: -11, depth: 0), Place(x: 0.33, y: 6, angle: 10, depth: 1), Place(x: -0.165, y: -7, angle: -5, depth: 2), Place(x: 0.17, y: -5, angle: 5, depth: 3), Place(x: 0, y: 5, angle: -1.5, depth: 4)]

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width, 440), side = min(w * 0.33, g.size.height * 0.74)
            ZStack {
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                    let p = places[i], down = landed > i
                    ObjectThumb(card, side: side)
                        .rotationEffect(.degrees(down ? p.angle : p.angle * 2))
                        .scaleEffect(down ? 1 : 1.2)
                        .offset(x: p.x * w, y: p.y + (down || reduceMotion ? 0 : -30))
                        .opacity(down ? 1 : 0)
                        .zIndex(p.depth)
                }
                if stamped { StampLanding(label: "Pro", diameter: side * 0.66) { Haptic.stamp.play() }.offset(x: w * 0.135, y: g.size.height * 0.27).zIndex(9) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
        .task {
            if cards.isEmpty { cards = pick() }
            try? await Task.sleep(for: .milliseconds(180))
            while landed < cards.count, !Task.isCancelled {
                withAnimation(.spring(duration: 0.4, bounce: 0.18)) { landed += 1 }
                try? await Task.sleep(for: .milliseconds(110))
            }
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { stamped = true }
        }
    }

    /// Different kinds first, with covers first. The samples fill what is missing.
    private func pick() -> [CardModel] {
        let mine = app.library.allItems().filter { !$0.isArchived }.map { CardModel($0) }.sorted { $0.hasCover && !$1.hasCover }
        var out: [CardModel] = []
        for c in mine where out.count < 5 && !out.contains(where: { $0.kind == c.kind }) { out.append(c) }
        for c in Samples.cards where out.count < 5 && !out.contains(where: { $0.kind == c.kind }) { out.append(c) }
        return out
    }
}

/// Right after the purchase: a thank you, and an honest reminder when there is a trial.
private struct ProWelcome: View {
    let feature: ProFeature
    let done: () -> Void
    @Environment(AppModel.self) private var app
    @State private var reminder: Bool?
    @State private var hits = 0

    var body: some View {
        VStack(spacing: 26) {
            Spacer(minLength: 0)
            ReaderCard(name: app.preferences.ownerName, since: app.preferences.memberSince, kinds: app.library.allItems().map(\.kind), stamped: false)
                .overlay(alignment: .bottomTrailing) { StampLanding(label: "Pro", diameter: 104, isSeal: false) { hits += 1; Haptic.stamp.play(); Haptic.success.play() }.padding(12) }
                .modifier(Thud(trigger: hits))
                .frame(maxWidth: 400)
            VStack(spacing: 10) {
                Text("O Pro é seu").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text("Obrigado por apoiar o Acervo. Seu carimbo já está na carteirinha.").foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineSpacing(2)
            }
            if let end = trialEnd {
                Button {
                    Task { let ok = await TrialReminder.schedule(before: end); withAnimation(Motion.settle) { reminder = ok } }
                } label: {
                    Label(reminder == true ? "Vamos avisar 2 dias antes" : reminder == false ? "As notificações estão desligadas nos Ajustes" : "Avisar 2 dias antes da cobrança", systemImage: reminder == true ? "checkmark" : "bell").contentTransition(.opacity)
                }
                .buttonStyle(.glass).controlSize(.large).disabled(reminder != nil)
            }
            Spacer(minLength: 0)
            Button(action: done) { Text("Continuar").font(.headline).frame(maxWidth: 440, minHeight: 28) }
                .buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large).keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("paywallDone")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Nil once it is too late to warn, so the button never offers what it cannot do.
    private var trialEnd: Date? { app.pro.membership.flatMap { m in m.isTrial && m.renews ? m.expires.flatMap { TrialReminder.date(before: $0) == nil ? nil : $0 } : nil } }
}

// MARK: Gates

/// Shows what was asked for, or the offer first. The answer is taken once, so a sheet never changes while it closes.
struct ProGate<Content: View>: View {
    let feature: ProFeature
    let isAllowed: (AppModel) -> Bool
    @ViewBuilder let content: () -> Content
    @Environment(AppModel.self) private var app
    @State private var isOpen: Bool?

    var body: some View {
        Group {
            if isOpen ?? isAllowed(app) { content() } else { offer }
        }
        .onAppear { if isOpen == nil { isOpen = isAllowed(app) } }
        // Things picked for a collection that was not created go back to rest.
        .onDisappear { if !app.router.isSelecting { app.router.selection = [] } }
    }

    private var offer: some View { PaywallView(feature: feature, onUnlock: { withAnimation(Motion.settle) { isOpen = true } }, staysOpen: true) }
}

extension View {
    /// The offer over the current screen. `onUnlock` finishes what the person had started.
    func paywall(_ feature: Binding<ProFeature?>, onUnlock: @escaping () -> Void = {}) -> some View {
        modifier(PaywallSheet(feature: feature, onUnlock: onUnlock))
    }
}

private struct PaywallSheet: ViewModifier {
    @Binding var feature: ProFeature?
    let onUnlock: () -> Void
    @Environment(AppModel.self) private var app
    func body(content: Content) -> some View {
        content.sheet(item: $feature) { f in PaywallView(feature: f, onUnlock: onUnlock).environment(app).tint(Ink.accent).preferredColorScheme(app.preferences.appearance.scheme) }
    }
}
