import AcervoKit
import SwiftUI

/// A cover set in type, for things that arrived without artwork.
struct TypeCover: View {
    let model: CardModel
    let width: CGFloat
    var serif = false

    var body: some View {
        let u = width / 150
        let ground = model.hasCover ? Cloth.color(model.seed) : model.tint
        VStack(alignment: .leading, spacing: 4 * u) {
            Text(model.title)
                .font(.system(size: (model.title.count > 34 ? 15 : model.title.count > 16 ? 19 : 25) * u, weight: serif ? .medium : .bold, design: serif ? .serif : .default))
                .tracking(serif ? 0 : -0.3 * u)
                .lineLimit(5)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if !model.subtitle.isEmpty {
                Text(model.subtitle).font(.system(size: 9.5 * u, weight: .medium, design: serif ? .serif : .default)).lineLimit(2).opacity(0.78)
            }
        }
        .padding(12 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white.opacity(0.94))
        .background(Color(ground))
    }
}

/// Keeps an angle that advances only while `isSpinning`, without jumping when paused.
struct Spinning<Content: View>: View {
    let isSpinning: Bool
    var secondsPerTurn = 2.4
    @ViewBuilder var content: Content
    @State private var banked = 0.0
    @State private var since: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: since == nil)) { t in
            content.rotationEffect(.degrees(banked + (since.map { t.date.timeIntervalSince($0) } ?? 0) / secondsPerTurn * 360))
        }
        .onChange(of: isSpinning && !reduceMotion, initial: true) { _, on in
            if on { since = .now } else if let s = since {
                banked = (banked + Date.now.timeIntervalSince(s) / secondsPerTurn * 360).truncatingRemainder(dividingBy: 360)
                since = nil
            }
        }
    }
}

struct Vinyl: View {
    let model: CardModel
    let diameter: CGFloat
    var isSpinning = false

    var body: some View {
        ZStack {
            Circle().fill(Color(light: "#0E0E0E", dark: "#1B1C1C"))
            Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
            Canvas { @Sendable ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2
                for i in 0..<26 {
                    let radius = r * (0.40 + 0.56 * Double(i) / 25)
                    let gap = i % 7 == 6
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(gap ? 0.13 : 0.05)), lineWidth: gap ? 0.8 : 0.5)
                }
            }
            // The sheen belongs to the lamp, not to the record, so it stays still.
            Circle().fill(AngularGradient(stops: [
                .init(color: .clear, location: 0.03), .init(color: .white.opacity(0.17), location: 0.10), .init(color: .clear, location: 0.18),
                .init(color: .clear, location: 0.53), .init(color: .white.opacity(0.13), location: 0.60), .init(color: .clear, location: 0.68),
            ], center: .center))
            Spinning(isSpinning: isSpinning) {
                ZStack {
                    Circle().fill(Color(model.tint.tamed(brightness: 0.45...0.85, saturation: 0.1...0.75)))
                    VStack(spacing: diameter * 0.115) {
                        Text(model.title).font(.system(size: diameter * 0.036, weight: .bold)).lineLimit(1)
                        Text(model.subtitle).font(.system(size: diameter * 0.03, weight: .medium)).lineLimit(1)
                    }
                    .frame(width: diameter * 0.26)
                    .foregroundStyle(.white.opacity(0.9))
                    Circle().stroke(.black.opacity(0.18), lineWidth: 0.6).padding(diameter * 0.012)
                }
                .frame(width: diameter * 0.34, height: diameter * 0.34)
            }
            Circle().fill(Ink.desk).frame(width: diameter * 0.032, height: diameter * 0.032)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Record sleeve with the vinyl slipping out.
struct MusicObject: View {
    let model: CardModel
    let width: CGFloat
    var openness: CGFloat = 0
    var isPlaying = false

    var body: some View {
        let u = width / 170, side = width * 0.87, disc = side * 0.93
        ZStack(alignment: .leading) {
            Vinyl(model: model, diameter: disc, isSpinning: isPlaying)
                .resting(u)
                .offset(x: width - disc + openness * side * 0.42)
            Cover(model: model, width: side) { TypeCover(model: model, width: side) }
                .frame(width: side, height: side)
                .overlay(alignment: .leading) { LinearGradient(colors: [.white.opacity(0.28), .black.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 5 * u) }
                .overlay(alignment: .trailing) { LinearGradient(colors: [.clear, .black.opacity(0.16)], startPoint: .leading, endPoint: .trailing).frame(width: 4 * u) }
                .clipShape(RoundedRectangle(cornerRadius: 2 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 2 * u, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.5))
                .resting(u)
        }
        .frame(width: width, height: side, alignment: .leading)
    }
}

/// Compact cassette with the show artwork on its label.
struct PodcastObject: View {
    let model: CardModel
    let width: CGFloat
    var isPlaying = false

    var body: some View {
        let u = width / 170, h = width * 0.64
        let shell = model.tint.tamed(brightness: 0.24...0.46, saturation: 0.05...0.6)
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 7 * u, style: .continuous).fill(Color(shell))
                .overlay(RoundedRectangle(cornerRadius: 7 * u, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
            VStack(spacing: 0) {
                HStack(spacing: 7 * u) {
                    Cover(model: model, width: 34 * u) { TypeCover(model: model, width: 34 * u) }
                        .frame(width: 34 * u, height: 34 * u)
                        .clipShape(RoundedRectangle(cornerRadius: 2 * u, style: .continuous))
                    VStack(alignment: .leading, spacing: 2 * u) {
                        Text(model.title).font(.system(size: 10.5 * u, weight: .semibold)).lineLimit(2)
                        Text(model.subtitle.nilIfBlank ?? model.siteLabel).font(.system(size: 9 * u)).lineLimit(1).opacity(0.7)
                    }
                    .foregroundStyle(Color(hexString: "#22201C"))
                    Spacer(minLength: 0)
                }
                .padding(6 * u)
                ZStack {
                    Rectangle().fill(Color(shell.mixed(with: .white, 0.28)))
                    window(u)
                }
                .frame(height: 29 * u)
            }
            .background(Color(hexString: "#F1ECDF"))
            .clipShape(RoundedRectangle(cornerRadius: 4 * u, style: .continuous))
            .padding(.horizontal, 10 * u)
            .padding(.top, 8 * u)
            Trapezoid(inset: 0.08).fill(.black.opacity(0.22)).frame(width: 96 * u, height: 14 * u).frame(maxHeight: .infinity, alignment: .bottom)
            if let d = model.meta.durationText {
                Text(d).font(.system(size: 9 * u, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 2 * u)
            }
            Canvas { @Sendable [u] ctx, s in
                for p in [CGPoint(x: 5, y: 5), CGPoint(x: s.width / u - 5, y: 5), CGPoint(x: 5, y: s.height / u - 6), CGPoint(x: s.width / u - 5, y: s.height / u - 6)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: (p.x - 1.6) * u, y: (p.y - 1.6) * u, width: 3.2 * u, height: 3.2 * u)), with: .color(.black.opacity(0.38)))
                }
            }
        }
        .frame(width: width, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 7 * u, style: .continuous))
        .resting(u)
    }

    private func window(_ u: CGFloat) -> some View {
        ZStack {
            Capsule().fill(Color(white: 0.09)).frame(width: 84 * u, height: 21 * u)
            HStack(spacing: 34 * u) { reel(u, load: 0.95); reel(u, load: 0.55) }
        }
    }

    private func reel(_ u: CGFloat, load: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(hexString: "#3A2A20")).frame(width: 20 * u * load, height: 20 * u * load)
            Spinning(isSpinning: isPlaying, secondsPerTurn: 4) {
                ZStack {
                    Circle().fill(Color(white: 0.92)).frame(width: 11 * u, height: 11 * u)
                    ForEach(0..<6, id: \.self) { i in
                        Rectangle().fill(Color(white: 0.09)).frame(width: 1.6 * u, height: 3 * u).offset(y: -3.6 * u).rotationEffect(.degrees(Double(i) * 60))
                    }
                    Circle().fill(Color(white: 0.09)).frame(width: 4 * u, height: 4 * u)
                }
            }
        }
        .frame(width: 20 * u, height: 20 * u)
    }
}

nonisolated struct Trapezoid: Shape {
    var inset: CGFloat
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX + r.width * inset, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - r.width * inset, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

extension Color {
    init(hexString: String) { self.init(HexColor(hexString) ?? .black) }
}

/// Paper ticket: poster on top, torn-off stub with the details below.
struct MovieObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170
        let poster = width / ObjectMetrics.posterAspect(model.hasCover ? model.aspect : 0)
        let stub = width * 0.36
        VStack(spacing: 0) {
            Cover(model: model, width: width) { TypeCover(model: model, width: width) }
                .frame(width: width, height: poster)
            HStack(alignment: .top, spacing: 8 * u) {
                VStack(alignment: .leading, spacing: 3 * u) {
                    Text(model.title).font(.system(size: 12 * u, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.85).foregroundStyle(Ink.print)
                    Text(facts).font(.system(size: 9.5 * u)).monospacedDigit().lineLimit(1).foregroundStyle(Ink.printSoft)
                    if let r = model.meta.ratingText {
                        HStack(spacing: 2.5 * u) {
                            Image(systemName: "star.fill").font(.system(size: 7.5 * u))
                            Text(r).font(.system(size: 9.5 * u, weight: .semibold)).monospacedDigit()
                        }
                        .foregroundStyle(Ink.print)
                    }
                }
                Spacer(minLength: 0)
                Barcode(seed: model.seed).fill(Ink.print.opacity(0.82)).frame(width: 13 * u, height: stub - 20 * u)
            }
            .padding(.horizontal, 10 * u)
            .padding(.top, 10 * u)
            .frame(width: width, height: stub, alignment: .top)
            .background(Ink.paper)
            .overlay(alignment: .top) {
                Line().stroke(Ink.printSoft.opacity(0.45), style: StrokeStyle(lineWidth: 1.1 * u, lineCap: .round, dash: [0.4 * u, 4.2 * u])).frame(height: 1).padding(.horizontal, 9 * u)
            }
        }
        .clipShape(TicketShape(notchY: poster, notch: 5.5 * u, corner: 4 * u), style: FillStyle(eoFill: true))
        .resting(u)
    }

    private var facts: String {
        [model.meta.year.map(String.init), model.meta.runtimeText].compactMap(\.self).joined(separator: "  ").nilIfBlank ?? model.subtitle.nilIfBlank ?? model.siteLabel
    }
}

nonisolated struct Line: Shape {
    func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.minX, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
}

nonisolated struct TicketShape: Shape {
    var notchY: CGFloat
    var notch: CGFloat
    var corner: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadius: corner, style: .continuous)
        var bites = Path()
        for x in [r.minX, r.maxX] { bites.addEllipse(in: CGRect(x: x - notch, y: notchY - notch, width: notch * 2, height: notch * 2)) }
        p = p.subtracting(bites)
        return p
    }
}

nonisolated struct Barcode: Shape {
    var seed: Int
    func path(in r: CGRect) -> Path {
        guard r.width > 0.5, r.height > 0 else { return Path() }
        var rng = Seeded(seed), p = Path(), y = r.minY
        while y < r.maxY {
            let h = CGFloat([1, 1, 2, 3].randomElement(using: &rng)!) * r.width / 13
            p.addRect(CGRect(x: r.minX, y: y, width: r.width, height: min(h, r.maxY - y)))
            y += h + CGFloat([1, 2, 2].randomElement(using: &rng)!) * r.width / 13
        }
        return p
    }
}

/// A frame of 35 mm film. Real holes, amber edge print with the running time.
struct VideoObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170
        let a = model.hasCover ? model.aspect : 0
        if ObjectMetrics.isVertical(a) { vertical(u) } else { horizontal(u, a) }
    }

    private let film = Color(light: "#17130F", dark: "#302923")
    private let amber = Color(hexString: "#F0A63C")

    private func horizontal(_ u: CGFloat, _ a: Double) -> some View {
        let frame = width / ObjectMetrics.clamp(a == 0 ? 1.78 : a, 1.3, 2)
        let band = width * 0.09
        return VStack(spacing: 0) {
            Color.clear.frame(height: band)
            Cover(model: model, width: width) { TypeCover(model: model, width: width) }
                .frame(width: width - 8 * u, height: frame)
                .clipShape(RoundedRectangle(cornerRadius: 2.5 * u, style: .continuous))
                .overlay(alignment: .bottom) { progress(u) }
            HStack(spacing: 4 * u) {
                Image(systemName: "play.fill").font(.system(size: 6.5 * u))
                if let d = model.meta.durationText { Text(d).font(.system(size: 9.5 * u, weight: .semibold, design: .monospaced)).lineLimit(1) }
                Spacer(minLength: 0)
            }
            .foregroundStyle(amber)
            .padding(.leading, 8 * u)
            .frame(height: band)
        }
        .frame(width: width)
        .background { FilmBase(band: band, holesStart: 0.46).fill(film, style: FillStyle(eoFill: true)) }
        .resting(u)
    }

    private func vertical(_ u: CGFloat) -> some View {
        let band = width * 0.10, h = width * 1.35
        return Cover(model: model, width: width) { TypeCover(model: model, width: width) }
            .frame(width: width - band * 2, height: h - 8 * u)
            .clipShape(RoundedRectangle(cornerRadius: 2.5 * u, style: .continuous))
            .overlay(alignment: .bottom) { progress(u) }
            .frame(width: width, height: h)
            .background { FilmBase(band: band, holesStart: 0, isVertical: true).fill(film, style: FillStyle(eoFill: true)) }
            .resting(u)
    }

    @ViewBuilder private func progress(_ u: CGFloat) -> some View {
        if model.progress > 0.02 {
            GeometryReader { g in
                Rectangle().fill(amber).frame(width: g.size.width * model.progress).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 2.5 * u)
            .background(.black.opacity(0.45))
        }
    }
}

nonisolated struct FilmBase: Shape {
    var band: CGFloat
    /// The lower band leaves room for the edge print on its left.
    var holesStart: CGFloat
    var isVertical = false

    func path(in r: CGRect) -> Path {
        // Transitions measure shapes at zero size.
        guard band > 0.5, r.width > band, r.height > band else { return Path(r) }
        var p = Path(roundedRect: r, cornerRadius: band * 0.16, style: .continuous)
        let hole = CGSize(width: band * 0.42, height: band * 0.5), step = band * 0.86
        let length = isVertical ? r.height : r.width
        let n = max(0, Int((length - step * 0.5) / step))
        let offset = (length - CGFloat(n) * step) / 2 + step / 2
        for i in 0..<n {
            let t = offset + CGFloat(i) * step
            for far in [false, true] {
                if far, !isVertical, t < r.width * holesStart { continue }
                let across = (far ? (isVertical ? r.width : r.height) - band / 2 : band / 2)
                let c = isVertical ? CGPoint(x: across, y: t) : CGPoint(x: t, y: across)
                let s = isVertical ? CGSize(width: hole.height, height: hole.width) : hole
                p.addRoundedRect(in: CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height), cornerSize: CGSize(width: band * 0.1, height: band * 0.1))
            }
        }
        return p
    }
}

/// Game cartridge with the artwork as its label.
struct GameObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170
        let label = width * ObjectMetrics.cartridgeLabel(model.hasCover ? model.aspect : 0)
        let shell = model.tint.tamed(brightness: 0.20...0.34, saturation: 0.05...0.4)
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 0) { ridges(u); Spacer(); ridges(u) }.padding(.horizontal, 11 * u)
                Text(platform).font(.system(size: 8.5 * u, weight: .semibold)).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
                    .padding(.horizontal, 8 * u).frame(height: 13 * u).frame(minWidth: 62 * u)
                    .background(Capsule().fill(.black.opacity(0.24)))
            }
            .frame(height: 22 * u)
            Cover(model: model, width: width) { TypeCover(model: model, width: width) }
                .frame(width: width * 0.86, height: label)
                .clipShape(RoundedRectangle(cornerRadius: 4 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4 * u, style: .continuous).strokeBorder(.black.opacity(0.35), lineWidth: 1))
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            Triangle().fill(.black.opacity(0.28)).frame(width: 13 * u, height: 7 * u).padding(.bottom, 13 * u)
        }
        .frame(width: width, height: label + width * 0.32)
        .background {
            CartridgeShape(corner: 7 * u, foot: 6 * u).fill(Color(shell))
                .overlay(CartridgeShape(corner: 7 * u, foot: 6 * u).stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
        .resting(u)
    }

    private var platform: String { model.meta.platform?.nilIfBlank ?? model.siteLabel.nilIfBlank ?? ItemKind.game.title }

    private func ridges(_ u: CGFloat) -> some View {
        VStack(spacing: 2.2 * u) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(.black.opacity(0.3)).frame(width: 24 * u, height: 1.8 * u) } }
    }
}

nonisolated struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath()
        }
    }
}

nonisolated struct CartridgeShape: Shape {
    var corner: CGFloat
    var foot: CGFloat
    func path(in r: CGRect) -> Path {
        let top = Path(roundedRect: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - foot), cornerRadius: corner, style: .continuous)
        let bottom = Path(roundedRect: CGRect(x: r.minX + r.width * 0.1, y: r.maxY - foot * 3, width: r.width * 0.8, height: foot * 3), cornerRadius: foot * 0.4, style: .continuous)
        return top.union(bottom)
    }
}
