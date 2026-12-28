import AcervoKit
import SwiftUI

/// The library's date stamp. It lands on whatever was just saved.
public struct DateStamp: View {
    let date: Date
    let label: String
    let diameter: CGFloat
    let isSeal: Bool

    /// Ink reads on paper. A seal is a filled disc that reads on any cover.
    public init(date: Date = .now, label: String? = nil, diameter: CGFloat = 96, isSeal: Bool = false) {
        self.date = date
        self.label = label ?? String(localized: "Guardado")
        self.diameter = diameter
        self.isSeal = isSeal
    }

    public var body: some View {
        let d = diameter
        ZStack {
            if isSeal { Circle().fill(Ink.accentFill).padding(-d * 0.045) }
            Circle().strokeBorder(lineWidth: d * (isSeal ? 0.022 : 0.035))
            Circle().strokeBorder(lineWidth: d * 0.014).padding(d * 0.225)
            CircularText(text: "Acervo", radius: d * 0.385, size: d * 0.115)
            CircularText(text: label, radius: d * 0.385, size: d * 0.095, isBottom: true)
            Text(date.formatted(.dateTime.day(.twoDigits).month(.abbreviated).year(.twoDigits)).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " de ", with: " ").uppercased())
                .font(.system(size: d * 0.165, weight: .heavy).monospacedDigit())
                .tracking(-0.2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, d * 0.03)
                .frame(width: d * 1.04, height: d * 0.27)
                .background { Rectangle().fill(.clear).overlay(Rectangle().strokeBorder(lineWidth: d * 0.028)) }
                .background { if isSeal { Rectangle().fill(Ink.accentFill) } else { Rectangle().fill(.black).blendMode(.destinationOut) } }
        }
        .foregroundStyle(isSeal ? Color.white : Ink.accent)
        .frame(width: d * 1.06, height: d)
        .compositingGroup()
        .mask { if isSeal { Rectangle().padding(-d * 0.1) } else { InkTexture(seed: Int(date.timeIntervalSince1970)) } }
        .shadow(color: .black.opacity(isSeal ? 0.28 : 0), radius: d * 0.03, y: d * 0.015)
        .rotationEffect(.degrees(-9))
        .accessibilityLabel(Text("\(label) em \(date.formatted(date: .long, time: .omitted))"))
    }
}

/// Uneven ink: small specks where the rubber did not touch the paper.
struct InkTexture: View {
    let seed: Int
    var body: some View {
        Canvas { @Sendable [seed] ctx, size in
            var rng = Seeded(seed)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.92)))
            ctx.blendMode = .destinationOut
            for _ in 0..<Int(size.width * 1.7) {
                let s = CGFloat.random(in: 0.3...1.5, using: &rng) * size.width / 96
                let r = CGRect(x: .random(in: 0...size.width, using: &rng), y: .random(in: 0...size.height, using: &rng), width: s, height: s * .random(in: 0.6...1.6, using: &rng))
                ctx.fill(Path(ellipseIn: r), with: .color(.black.opacity(.random(in: 0.25...0.95, using: &rng))))
            }
        }
    }
}

/// Drops the stamp with weight. `onImpact` runs on the frame it touches the paper.
public struct StampLanding: View {
    let date: Date
    let label: String?
    let diameter: CGFloat
    let isSeal: Bool
    let onImpact: () -> Void
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(date: Date = .now, label: String? = nil, diameter: CGFloat = 96, isSeal: Bool = true, onImpact: @escaping () -> Void = {}) {
        self.date = date; self.label = label; self.diameter = diameter; self.isSeal = isSeal; self.onImpact = onImpact
    }

    public var body: some View {
        DateStamp(date: date, label: label, diameter: diameter, isSeal: isSeal)
            .scaleEffect(landed || reduceMotion ? 1 : 1.7)
            .opacity(landed ? 1 : 0)
            .task {
                guard !landed else { return }
                if reduceMotion {
                    withAnimation(.linear(duration: 0.2)) { landed = true }
                    onImpact()
                    return
                }
                try? await Task.sleep(for: .milliseconds(120))
                withAnimation(.timingCurve(0.5, 0, 0.9, 0.4, duration: 0.15)) { landed = true }
                try? await Task.sleep(for: .milliseconds(140))
                onImpact()
            }
    }
}

/// Paper gives a little when the stamp hits.
public struct Thud: ViewModifier {
    let trigger: Int
    public init(trigger: Int) { self.trigger = trigger }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : trigger) { v, s in v.scaleEffect(s) } keyframes: { _ in
            CubicKeyframe(0.972, duration: 0.06)
            SpringKeyframe(1, duration: 0.35, spring: .init(duration: 0.3, bounce: 0.35))
        }
    }
}
