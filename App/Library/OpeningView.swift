import AcervoDesign
import AcervoKit
import SwiftUI

/// The first second of the app: five books drop on a shelf and a record rolls in to finish the name.
struct OpeningView: View {
    /// Called once everything is still. The library is built then, so it never competes with the movement.
    let onSettle: () -> Void
    let onEnd: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = 0
    @State private var rolled = false
    @State private var nudged = false
    @State private var hasEnded = false

    private struct Book { var letter: String; var cloth: Color; var width, height: CGFloat; var bands: Bool }
    private static let books = [
        Book(letter: "A", cloth: Color(light: "#7A2E2A", dark: "#8A3833"), width: 46, height: 132, bands: true),
        Book(letter: "C", cloth: Color(light: "#20435C", dark: "#2B5573"), width: 38, height: 150, bands: false),
        Book(letter: "E", cloth: Color(light: "#B98429", dark: "#B98429"), width: 42, height: 118, bands: true),
        Book(letter: "R", cloth: Color(light: "#4B3B52", dark: "#5E4B67"), width: 36, height: 142, bands: false),
        Book(letter: "V", cloth: Color(light: "#A4483B", dark: "#AE5143"), width: 44, height: 126, bands: true),
    ]
    private static let disc: CGFloat = 92

    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width / 380, 1.25)
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 3 * u) {
                    ForEach(Self.books.indices, id: \.self) { i in book(i, u) }
                    record(u, from: g.size.width / 2 + Self.disc * u)
                }
                Capsule().fill(.primary.opacity(0.22)).frame(width: 326 * u, height: 3 * u)
                    .scaleEffect(x: landed > 0 ? 1 : 0.2).opacity(landed > 0 ? 1 : 0)
            }
            // Clears the desk before the desk itself goes, or it would show through the library.
            .compositingGroup()
            .scaleEffect(hasEnded && !reduceMotion ? 1.07 : 1)
            .opacity(hasEnded ? 0 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Ink.desk)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { end() }
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func book(_ i: Int, _ u: CGFloat) -> some View {
        let b = Self.books[i], down = landed > i
        return UnevenRoundedRectangle(topLeadingRadius: 4 * u, bottomLeadingRadius: 1.5 * u, bottomTrailingRadius: 1.5 * u, topTrailingRadius: 4 * u, style: .continuous)
            .fill(b.cloth)
            // The rounded back of a spine catches the light in the middle.
            .overlay(LinearGradient(colors: [.black.opacity(0.22), .white.opacity(0.12), .black.opacity(0.18)], startPoint: .leading, endPoint: .trailing))
            .overlay {
                VStack {
                    if b.bands { band(u) }
                    Spacer()
                    band(u)
                }
                .padding(.vertical, 12 * u)
            }
            .overlay { Text(b.letter).font(.system(size: 29 * u, weight: .semibold, design: .serif)).foregroundStyle(Color(light: "#F6EFDD", dark: "#F6EFDD")) }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4 * u, bottomLeadingRadius: 1.5 * u, bottomTrailingRadius: 1.5 * u, topTrailingRadius: 4 * u, style: .continuous))
            .frame(width: b.width * u, height: b.height * u)
            // The record bumps the last books harder than the first ones.
            .rotationEffect(.degrees(nudged ? -1.1 * Double(i) : 0), anchor: .bottomLeading)
            .offset(y: down ? 0 : -70 * u)
            .opacity(down ? 1 : 0)
    }

    private func band(_ u: CGFloat) -> some View {
        Rectangle().fill(Color(light: "#F6EFDD", dark: "#F6EFDD").opacity(0.55)).frame(height: 1.5 * u)
    }

    private func record(_ u: CGFloat, from distance: CGFloat) -> some View {
        let d = Self.disc * u
        return ZStack {
            Circle().fill(Color(light: "#191B1C", dark: "#26292A"))
            ForEach([0.9, 0.78, 0.66, 0.54], id: \.self) { Circle().stroke(.white.opacity(0.1), lineWidth: 1).frame(width: d * $0) }
            // Two bands of light, so the rolling shows.
            Circle().fill(AngularGradient(colors: [.white.opacity(0.2), .clear, .clear, .white.opacity(0.2), .clear, .clear, .white.opacity(0.2)], center: .center))
            Circle().fill(Ink.accentFill).frame(width: d * 0.4)
            Circle().fill(Ink.desk).frame(width: d * 0.09)
        }
        .frame(width: d, height: d)
        // Rolls without sliding: it turns exactly as much as it travels.
        .rotationEffect(.radians(rolled ? 0 : distance / (d / 2)))
        .offset(x: rolled ? 0 : distance)
    }

    private func play() async {
        guard !reduceMotion else {
            landed = Self.books.count
            rolled = true
            onSettle()
            try? await Task.sleep(for: .milliseconds(550))
            return end()
        }
        // One frame with the empty desk, the same the system was already showing.
        try? await Task.sleep(for: .milliseconds(30))
        withAnimation(.timingCurve(0.3, 0.3, 0.45, 1, duration: 0.5)) { rolled = true }
        for i in Self.books.indices {
            withAnimation(.spring(duration: 0.3, bounce: 0.2)) { landed = i + 1 }
            try? await Task.sleep(for: .milliseconds(45))
        }
        try? await Task.sleep(for: .milliseconds(190))
        Haptic.soft.play()
        withAnimation(.easeOut(duration: 0.07)) { nudged = true }
        try? await Task.sleep(for: .milliseconds(70))
        withAnimation(.spring(duration: 0.26, bounce: 0.35)) { nudged = false }
        try? await Task.sleep(for: .milliseconds(150))
        onSettle()
        try? await Task.sleep(for: .milliseconds(110))
        end()
    }

    private func end() {
        guard !hasEnded else { return }
        onSettle()
        withAnimation(.easeIn(duration: 0.13)) { hasEnded = true } completion: { onEnd() }
    }
}
