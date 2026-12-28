import AcervoKit
import SwiftUI

/// A hardcover seen slightly from above. `openness` swings the cover open.
struct BookObject: View {
    let model: CardModel
    let width: CGFloat
    var openness: CGFloat = 0

    var body: some View {
        let u = width / 170
        let w = width * 0.86, h = w / ObjectMetrics.clamp(model.hasCover && model.aspect > 0 ? model.aspect : 0.67, 0.6, 0.82)
        let d = width * 0.055
        let board = model.tint.tamed(brightness: 0.14...0.5)
        ZStack(alignment: .topLeading) {
            PageBlock(front: CGSize(width: w, height: h), depth: d, board: Color(board))
            // First leaf, only seen while the cover is open.
            VStack(spacing: 6 * u) {
                Text(model.title).font(.system(size: 11 * u, weight: .medium, design: .serif)).multilineTextAlignment(.center).lineLimit(4)
                Text(model.subtitle).font(.system(size: 9 * u, design: .serif)).italic().lineLimit(2).opacity(0.7)
            }
            .foregroundStyle(Color(hexString: "#2A2724"))
            .padding(16 * u)
            .frame(width: w - 2 * u, height: h - 2 * u)
            .background(Color(hexString: "#F6F1E6"))
            .opacity(openness > 0.01 ? 1 : 0)
            front(u, w, h)
                .rotation3DEffect(.degrees(-68 * openness), axis: (0, 1, 0), anchor: .leading, perspective: 0.45)
        }
        .frame(width: w + d, height: h + d * 0.7, alignment: .topLeading)
        .resting(u)
        .frame(width: width, alignment: .center)
    }

    private func front(_ u: CGFloat, _ w: CGFloat, _ h: CGFloat) -> some View {
        Cover(model: model, width: w) { ClothCover(model: model, width: w) }
            .frame(width: w, height: h)
            .overlay(alignment: .leading) {
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.20), location: 0), .init(color: .white.opacity(0.04), location: 0.42),
                    .init(color: .black.opacity(0.26), location: 0.56), .init(color: .white.opacity(0.16), location: 0.70), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
                .frame(width: 15 * u)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 1.5 * u, bottomLeadingRadius: 1.5 * u, bottomTrailingRadius: 3 * u, topTrailingRadius: 3 * u, style: .continuous))
    }
}

/// Clothbound cover with a blind-stamped frame, for books without artwork.
struct ClothCover: View {
    let model: CardModel
    let width: CGFloat
    var body: some View {
        let u = width / 146
        VStack(spacing: 7 * u) {
            Text(model.title).font(.system(size: (model.title.count > 40 ? 13 : 17) * u, weight: .medium, design: .serif)).multilineTextAlignment(.center).lineLimit(5)
            if !model.subtitle.isEmpty {
                Rectangle().frame(width: 22 * u, height: 0.8 * u).opacity(0.6)
                Text(model.subtitle).font(.system(size: 9.5 * u, design: .serif)).multilineTextAlignment(.center).lineLimit(2).opacity(0.85)
            }
        }
        .foregroundStyle(Color(hexString: "#EBDDB5"))
        .padding(.horizontal, 22 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            Rectangle().strokeBorder(Color(hexString: "#EBDDB5").opacity(0.55), lineWidth: 1 * u).padding(EdgeInsets(top: 9 * u, leading: 17 * u, bottom: 9 * u, trailing: 9 * u))
        }
        .background(Color(Cloth.color(model.seed)))
    }
}

/// Right and bottom faces of the closed book.
struct PageBlock: View {
    let front: CGSize
    let depth: CGFloat
    let board: Color

    var body: some View {
        Canvas { @Sendable [front, depth, board] ctx, _ in
            let w = front.width, h = front.height, d = depth, dy = depth * 0.7
            var right = Path(), bottom = Path()
            right.addLines([CGPoint(x: w - 1, y: 0), CGPoint(x: w + d, y: dy), CGPoint(x: w + d, y: h + dy), CGPoint(x: w - 1, y: h)]); right.closeSubpath()
            bottom.addLines([CGPoint(x: 0, y: h - 1), CGPoint(x: w, y: h - 1), CGPoint(x: w + d, y: h + dy), CGPoint(x: d, y: h + dy)]); bottom.closeSubpath()
            ctx.fill(right, with: .color(Ink.pages))
            ctx.fill(bottom, with: .color(Ink.pagesUnder))
            for i in 1..<7 {
                let t = CGFloat(i) / 7
                var a = Path(), b = Path()
                a.move(to: CGPoint(x: w + d * t, y: dy * t)); a.addLine(to: CGPoint(x: w + d * t, y: h + dy * t))
                b.move(to: CGPoint(x: d * t, y: h + dy * t)); b.addLine(to: CGPoint(x: w + d * t, y: h + dy * t))
                ctx.stroke(a, with: .color(.black.opacity(0.10)), lineWidth: 0.5)
                ctx.stroke(b, with: .color(.black.opacity(0.12)), lineWidth: 0.5)
            }
            // Back board peeking past the pages.
            var back = Path()
            back.move(to: CGPoint(x: w + d, y: dy)); back.addLine(to: CGPoint(x: w + d, y: h + dy)); back.addLine(to: CGPoint(x: d, y: h + dy))
            ctx.stroke(back, with: .color(board), style: StrokeStyle(lineWidth: max(1.4, d * 0.2), lineJoin: .round))
        }
        .frame(width: front.width + depth + 2, height: front.height + depth * 0.7 + 2)
        .allowsHitTesting(false)
    }
}

/// Scissor-cut edges: long straight snips, never perfectly square.
nonisolated struct ScissorCut: Shape {
    var seed: Int
    var amount: CGFloat
    func path(in r: CGRect) -> Path {
        var rng = Seeded(seed)
        func j() -> CGFloat { CGFloat.random(in: 0...max(amount, 0), using: &rng) }
        var pts: [CGPoint] = []
        for t in [0, 0.38, 0.72] { pts.append(CGPoint(x: r.minX + r.width * t + (t == 0 ? j() : 0), y: r.minY + j())) }
        for t in [0, 0.3, 0.64] { pts.append(CGPoint(x: r.maxX - j(), y: r.minY + r.height * t)) }
        for t in [0, 0.42, 0.7] { pts.append(CGPoint(x: r.maxX - r.width * t - (t == 0 ? j() : 0), y: r.maxY - j())) }
        for t in [0, 0.35, 0.7] { pts.append(CGPoint(x: r.minX + j(), y: r.maxY - r.height * t)) }
        return Path { $0.addLines(pts); $0.closeSubpath() }
    }
}

/// Newspaper clipping with a ribbon that marks how far the reading went.
struct ArticleObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170, hasPhoto = model.hasCover
        VStack(alignment: .leading, spacing: 7 * u) {
            if hasPhoto {
                Cover(model: model, width: width) { Ink.paperEdge }
                    .frame(width: width - 20 * u, height: (width - 20 * u) / ObjectMetrics.clamp(model.aspect, 1.2, 2))
                    .saturation(0.88)
            }
            Text(model.title)
                .font(.system(size: (hasPhoto ? 14.5 : model.title.count > 70 ? 16 : 19) * u, weight: .bold, design: .serif))
                .lineLimit(hasPhoto ? 4 : 6)
                .foregroundStyle(Ink.print)
                .padding(.trailing, !hasPhoto && model.progress > 0.02 ? 18 * u : 0)
            if !model.excerpt.isEmpty {
                Text(model.excerpt).font(.system(size: 9.5 * u, design: .serif)).lineSpacing(1.5 * u).lineLimit(hasPhoto ? 3 : 7).foregroundStyle(Ink.printSoft)
            }
            Rectangle().fill(Ink.print.opacity(0.22)).frame(height: 0.6)
            HStack(spacing: 4 * u) {
                Text(model.siteLabel).lineLimit(1)
                Spacer(minLength: 4 * u)
                if let m = model.meta.readingMinutes { Text("\(m) min").monospacedDigit().fixedSize() }
            }
            .font(.system(size: 9 * u, weight: .medium, design: .serif))
            .foregroundStyle(Ink.printSoft)
        }
        .padding(EdgeInsets(top: 10 * u, leading: 10 * u, bottom: 9 * u, trailing: 10 * u))
        .frame(width: width, alignment: .leading)
        .background(ScissorCut(seed: model.seed, amount: 2.4 * u).fill(Ink.paper).resting(u))
        .overlay(alignment: .topTrailing) {
            if model.progress > 0.02 {
                Ribbon().fill(Ink.accentFill).frame(width: 9 * u, height: (16 + 34 * model.progress) * u).padding(.trailing, 14 * u).offset(y: -2 * u)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
            }
        }
    }
}

nonisolated struct Ribbon: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY - r.width * 0.5), CGPoint(x: r.minX, y: r.maxY)])
            p.closeSubpath()
        }
    }
}

/// Photo held by album corners.
struct PhotoObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170
        let h = width / ObjectMetrics.clamp(model.hasCover && model.aspect > 0 ? model.aspect : 1, 0.5, 2.1)
        Cover(model: model, width: width) { TypeCover(model: model, width: width) }
            .frame(width: width - 8 * u, height: h - 8 * u)
            .padding(4 * u)
            .background(Color(light: "#FFFFFF", dark: "#D9DBDA"))
            .resting(u)
            .overlay {
                ZStack {
                    corner(u, 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    corner(u, 90).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    corner(u, 180).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    corner(u, 270).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                .padding(-2 * u)
            }
    }

    private func corner(_ u: CGFloat, _ angle: Double) -> some View {
        CornerMount()
            .fill(Color(light: "#2B2E2F", dark: "#4A4F50"))
            .overlay(CornerMount().stroke(.white.opacity(0.14), lineWidth: 0.6))
            .frame(width: 21 * u, height: 21 * u)
            .rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
    }
}

nonisolated struct CornerMount: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        }
    }
}

/// Ruled index card. Text sits on the rules.
struct NoteObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170, line = width * 0.092, lines = ObjectMetrics.noteLines(model)
        let hasTitle = model.title != model.body.truncated(to: 80)
        VStack(alignment: .leading, spacing: 0) {
            Text(hasTitle ? model.title : model.createdAt.formatted(.dateTime.day().month(.wide)))
                .font(.system(size: 13 * u, weight: hasTitle ? .semibold : .regular, design: .serif))
                .foregroundStyle(hasTitle ? Ink.print : Ink.printSoft)
                .lineLimit(1)
                .frame(height: line * 2, alignment: .bottomLeading)
                .padding(.bottom, 3 * u)
            Text(model.body.isEmpty ? model.excerpt : model.body)
                .font(.system(size: 11 * u, design: .serif))
                .lineHeight(.exact(points: line))
                .foregroundStyle(Ink.print)
                .lineLimit(lines)
                .frame(height: line * CGFloat(lines), alignment: .topLeading)
        }
        .padding(.horizontal, 11 * u)
        .frame(width: width, height: width * 0.32 + line * CGFloat(lines), alignment: .topLeading)
        .background {
            Canvas { @Sendable [line, u] ctx, s in
                let first = line * 2 + 3 * u
                ctx.fill(Path(CGRect(x: 0, y: first, width: s.width, height: 1)), with: .color(Ink.marginRule))
                var y = first + line
                while y < s.height - 4 * u { ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 0.7)), with: .color(Ink.rule)); y += line }
            }
            .background(Ink.paper)
            .clipShape(RoundedRectangle(cornerRadius: 3 * u, style: .continuous))
        }
        .background(RoundedRectangle(cornerRadius: 3 * u, style: .continuous).fill(Ink.paper).resting(u))
    }
}
