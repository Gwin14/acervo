import AcervoDesign
import AcervoKit
import SwiftUI

/// Ten forgotten things, one at a time. Right keeps, left archives.
struct RediscoverView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var deck: [Item] = []
    @State private var drag = CGSize.zero
    @State private var kept = 0
    @State private var total = 0
    @State private var passed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if deck.isEmpty { done } else {
                    ZStack {
                        ForEach(Array(deck.prefix(3).enumerated()).reversed(), id: \.element.id) { i, item in card(item, i) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 28) {
                        action("archivebox", "Arquivar") { throwCard(-1) }
                        action("arrow.up.forward", "Abrir") { if let i = deck.first { dismiss(); app.router.push(.item(i.id)) } }
                        action("heart", "Favoritar") { if let i = deck.first { i.isFavorite = true; app.library.commit(i) }; throwCard(1) }
                    }
                    Text("\(total - deck.count + 1) de \(total)").font(.footnote).foregroundStyle(Ink.quiet).monospacedDigit().contentTransition(.numericText())
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AmbientDesk(deck.first?.palette.first).ignoresSafeArea().animation(Motion.settle, value: deck.first?.id))
            .navigationTitle("Redescobrir")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar", systemImage: "xmark") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 520, height: 640)
        #endif
        .onAppear {
            guard deck.isEmpty, total == 0 else { return }
            let all = app.library.allItems().filter { !$0.isArchived }
            let old = all.filter { ($0.openedAt ?? $0.createdAt) < .now.addingTimeInterval(-7 * 86_400) }
            deck = Array((old.count >= 5 ? old : all).shuffled().prefix(10))
            total = deck.count
        }
    }

    private func card(_ item: Item, _ depth: Int) -> some View {
        let top = depth == 0
        let model = CardModel.cached(item)
        let w = min(260, 380 / max(1, ObjectMetrics.ratio(model)))
        return VStack(spacing: 18) {
            ObjectView(model, width: w, openness: item.kind == .music ? 0.3 : 0)
            VStack(spacing: 4) {
                if !item.kind.printsOwnTitle { Text(item.displayTitle).font(.headline).multilineTextAlignment(.center).lineLimit(2) }
                Text("Guardado \(item.createdAt.formatted(.relative(presentation: .named)))").font(.subheadline).foregroundStyle(Ink.quiet)
            }
        }
        .frame(maxWidth: 320)
        .opacity(top ? 1 : 0.0)
        .scaleEffect(top ? 1 : 0.95)
        .offset(top ? drag : .zero)
        .rotationEffect(.degrees(top && !reduceMotion ? drag.width / 22 : 0), anchor: .bottom)
        .gesture(DragGesture()
            .onChanged { g in
                guard top else { return }
                drag = CGSize(width: g.translation.width, height: g.translation.height * 0.3)
                let now = abs(drag.width) > 110
                if now != passed { passed = now; if now { Haptic.tick.play() } }
            }
            .onEnded { g in
                guard top else { return }
                let aim = g.predictedEndTranslation.width
                if abs(aim) > 170 { throwCard(aim > 0 ? 1 : -1) } else { withAnimation(Motion.lively) { drag = .zero } }
                passed = false
            })
        .allowsHitTesting(top)
    }

    private func throwCard(_ direction: CGFloat) {
        guard let item = deck.first else { return }
        withAnimation(.spring(duration: 0.35, bounce: 0)) { drag = CGSize(width: direction * 620, height: 20) }
        if direction < 0 { app.library.setArchived([item], true) } else { kept += 1; app.library.markOpened(item) }
        Haptic.soft.play()
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 210))
            drag = .zero
            withAnimation(Motion.settle) { _ = deck.removeFirst() }
        }
    }

    private func action(_ symbol: String, _ title: LocalizedStringKey, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).font(.title3).frame(width: 40, height: 40) }.buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).accessibilityLabel(Text(title)).help(Text(title))
    }

    private var done: some View {
        VStack(spacing: 22) {
            if total > 0 { StampLanding(label: String(localized: "Revisto"), diameter: 150) { Haptic.stamp.play() } }
            Text(total == 0 ? "Ainda não há o que redescobrir" : "Por hoje é isso").font(.title2.weight(.bold))
            Text(total == 0 ? "Guarde algumas coisas e volte daqui a uns dias." : "Você manteve \(kept) e arquivou \(total - kept).").foregroundStyle(Ink.quiet)
            Button("Concluir") { dismiss() }.buttonStyle(.glassProminent).tint(Ink.accentFill).controlSize(.large)
        }
        .frame(maxHeight: .infinity)
    }
}
