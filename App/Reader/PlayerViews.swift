import AcervoDesign
import AcervoKit
import SwiftUI

struct MiniPlayer: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let p = app.player
        if let t = p.track {
            HStack(spacing: 12) {
                Button { app.router.sheet = .nowPlaying } label: {
                    HStack(spacing: 12) {
                        ObjectThumb(t.card, side: 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(t.card.title).font(.subheadline.weight(.medium)).lineLimit(1)
                            Text(t.isPreview ? String(localized: "Prévia de 30 segundos") : t.card.subtitle).font(.caption).foregroundStyle(Ink.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { p.toggle(); Haptic.tick.play() } label: {
                    Image(systemName: p.isPlaying ? "pause.fill" : "play.fill").font(.title3).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel(Text(p.isPlaying ? "Pausar" : "Tocar"))
                Button { p.stop() } label: { Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.quiet).frame(width: 36, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel(Text("Fechar player"))
            }
            .padding(.horizontal, 12)
            .overlay(alignment: .bottom) {
                GeometryReader { g in Capsule().fill(Ink.accent).frame(width: g.size.width * p.progress, height: 2) }.frame(height: 2).padding(.horizontal, 18)
            }
        }
    }
}

struct NowPlayingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var scrub: Double?

    var body: some View {
        let p = app.player
        VStack(spacing: 28) {
            if let t = p.track {
                Spacer(minLength: 0)
                ObjectView(t.card, width: 270, openness: p.isPlaying ? 0.8 : 0.1, isPlaying: p.isPlaying)
                    .animation(Motion.lively, value: p.isPlaying)
                    .offset(x: t.card.kind == .music && p.isPlaying ? -34 : 0)
                    .animation(Motion.lively, value: p.isPlaying)
                VStack(spacing: 4) {
                    Text(t.card.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center).lineLimit(3)
                    Text(t.card.subtitle).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                VStack(spacing: 4) {
                    Slider(value: Binding { scrub ?? p.progress } set: { scrub = $0 }) { editing in
                        if !editing, let s = scrub { p.seek(to: s * p.duration); scrub = nil }
                    }
                    .tint(Ink.accent)
                    HStack {
                        Text(clock((scrub ?? p.progress) * p.duration))
                        Spacer()
                        Text("-" + clock(p.duration * (1 - (scrub ?? p.progress))))
                    }
                    .font(.caption).foregroundStyle(Ink.quiet).monospacedDigit()
                }
                HStack(spacing: 40) {
                    if !t.isPreview { Button { p.skip(-15) } label: { Image(systemName: "gobackward.15").font(.title) }.accessibilityLabel(Text("Voltar 15 segundos")) }
                    Button { p.toggle(); Haptic.soft.play() } label: { Image(systemName: p.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 38)).contentTransition(.symbolEffect(.replace)).frame(width: 64, height: 64) }.accessibilityLabel(Text(p.isPlaying ? "Pausar" : "Tocar"))
                    if !t.isPreview { Button { p.skip(30) } label: { Image(systemName: "goforward.30").font(.title) }.accessibilityLabel(Text("Avançar 30 segundos")) }
                }
                .buttonStyle(.plain)
                if !t.isPreview {
                    Menu {
                        ForEach([0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { r in Button { p.rate = Float(r) } label: { if p.rate == Float(r) { Label("\(r.formatted())x", systemImage: "checkmark") } else { Text(verbatim: "\(r.formatted())x") } } }
                    } label: { Text(verbatim: "\(Double(p.rate).formatted())x").font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 52, minHeight: 34) }
                        .buttonStyle(.glass).menuStyle(.button).fixedSize()
                }
                Spacer(minLength: 0)
            }
        }
        .padding(28)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmbientDesk(p.track?.card.palette.first).ignoresSafeArea())
        .onChange(of: p.track == nil) { _, gone in if gone { dismiss() } }
        #if os(macOS)
        .frame(width: 420, height: 560)
        .overlay(alignment: .topTrailing) { Button("Fechar", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.plain).padding(16) }
        #else
        .presentationDragIndicator(.visible)
        #endif
    }

    private func clock(_ s: Double) -> String {
        let t = Int(max(0, s.isFinite ? s : 0)), h = t / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}
