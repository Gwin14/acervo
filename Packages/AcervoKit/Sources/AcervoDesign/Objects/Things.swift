import AcervoKit
import SwiftUI

/// Product photo on a seamless sweep with a price tag on a string.
struct ProductObject: View {
    let model: CardModel
    let width: CGFloat
    var swing = 0

    var body: some View {
        let u = width / 170
        let h = width / ObjectMetrics.clamp(model.hasCover && model.aspect > 0 ? model.aspect : 1, 0.72, 1.4)
        Cover(model: model, width: width, melts: true) { TypeCover(model: model, width: width) }
            .frame(width: width, height: h)
            .background(LinearGradient(colors: [Color(light: "#FBFBFA", dark: "#DDDFDE"), Color(light: "#ECEEED", dark: "#C6C9C8")], startPoint: .top, endPoint: .bottom))
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: 4 * u, style: .continuous))
            .resting(u)
            .overlay(alignment: .topTrailing) {
                if let price = model.meta.price?.nilIfBlank { PriceTag(price: price, u: u, swing: swing).padding(.trailing, 9 * u) }
            }
    }
}

struct PriceTag: View {
    let price: String
    let u: CGFloat
    let swing: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: -4 * u) {
            Rectangle().fill(Color(hexString: "#8E8471")).frame(width: 0.9 * u, height: 20 * u)
            Text(price)
                .font(.system(size: 10.5 * u, weight: .bold)).monospacedDigit().lineLimit(1).fixedSize()
                .foregroundStyle(Color(hexString: "#2A2519"))
                .padding(EdgeInsets(top: 12 * u, leading: 8 * u, bottom: 6 * u, trailing: 8 * u))
                .background {
                    TagShape(cut: 7 * u, hole: 2.2 * u).fill(Color(hexString: "#EFE3C4"), style: FillStyle(eoFill: true)).shadow(color: .black.opacity(0.24), radius: 2 * u, y: 1.5 * u)
                }
        }
        .keyframeAnimator(initialValue: 5.0, trigger: reduceMotion ? 0 : swing) { view, angle in
            view.rotationEffect(.degrees(angle), anchor: .top)
        } keyframes: { _ in
            CubicKeyframe(-13, duration: 0.22)
            SpringKeyframe(5, duration: 1.5, spring: .init(mass: 1, stiffness: 60, damping: 3.4))
        }
        .offset(y: -3 * u)
    }
}

nonisolated struct TagShape: Shape {
    var cut: CGFloat
    var hole: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines([CGPoint(x: r.minX + cut, y: r.minY), CGPoint(x: r.maxX - cut, y: r.minY), CGPoint(x: r.maxX, y: r.minY + cut), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + cut)])
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: r.midX - hole, y: r.minY + cut * 0.55, width: hole * 2, height: hole * 2))
        return p
    }
}

/// 3.5 inch floppy, coloured by programming language, with a written label.
struct CodeObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170, h = width * 1.03
        let shell = (language ?? model.palette.first ?? HexColor("#33424C")!).tamed(brightness: 0.26...0.52, saturation: 0.12...0.62)
        ZStack(alignment: .top) {
            FloppyShape(corner: 5 * u, cut: 9 * u).fill(Color(shell))
            FloppyShape(corner: 5 * u, cut: 9 * u).stroke(.white.opacity(0.18), lineWidth: 0.8)
            shutter(u).offset(x: 6 * u)
            label(u).padding(.top, 66 * u).padding(.horizontal, 15 * u)
        }
        .overlay(alignment: .bottomLeading) { Rectangle().fill(.black.opacity(0.35)).frame(width: 6 * u, height: 6 * u).padding(.leading, 5 * u).padding(.bottom, 9 * u) }
        .overlay(alignment: .bottomTrailing) { Rectangle().fill(.black.opacity(0.35)).frame(width: 6 * u, height: 6 * u).padding(.trailing, 5 * u).padding(.bottom, 9 * u) }
        .frame(width: width, height: h)
        .background(FloppyShape(corner: 5 * u, cut: 9 * u).fill(Color(shell)).resting(u))
    }

    private var language: HexColor? {
        guard let l = model.meta.programmingLanguage else { return nil }
        let known = ["Swift": "#F05138", "TypeScript": "#3178C6", "JavaScript": "#C9A800", "Python": "#3572A5", "Rust": "#B7410E", "Go": "#00ADD8", "Ruby": "#A81D18", "C++": "#D0467A", "C": "#666666",
                     "Java": "#B07219", "Kotlin": "#8A62D8", "Shell": "#5C8F3B", "HTML": "#D6492A", "CSS": "#5A3E99", "PHP": "#4F5D95", "C#": "#178600", "Dart": "#00A3A0", "Zig": "#D48A1C", "Objective-C": "#438EFF", "Lua": "#2B2B8F", "Vue": "#3E9E6E"]
        return known[l].flatMap { HexColor($0) }
    }

    private func shutter(_ u: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            LinearGradient(colors: [Color(white: 0.80), Color(white: 0.92), Color(white: 0.70)], startPoint: .leading, endPoint: .trailing)
            Rectangle().fill(Color(white: 0.16)).frame(width: 15 * u, height: 38 * u).padding(.trailing, 11 * u)
        }
        .frame(width: 88 * u, height: 54 * u)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 2.5 * u, bottomTrailingRadius: 2.5 * u))
        .overlay(alignment: .leading) { Rectangle().fill(.black.opacity(0.28)).frame(width: 1) }
    }

    private func label(_ u: CGFloat) -> some View {
        let snippet = model.host.isEmpty && !model.body.isEmpty
        return VStack(alignment: .leading, spacing: 4 * u) {
            if snippet {
                Text(model.body).font(.system(size: 8.5 * u, design: .monospaced)).lineLimit(8)
            } else {
                Text(model.title).font(.system(size: 12.5 * u, weight: .semibold, design: .monospaced)).lineLimit(2).minimumScaleFactor(0.7)
                Text(model.excerpt).font(.system(size: 9 * u)).lineLimit(3).opacity(0.72)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4 * u) {
                if let l = model.meta.programmingLanguage { Text(l) }
                Spacer(minLength: 0)
                if let s = model.meta.stars, s > 0 {
                    Image(systemName: "star.fill").font(.system(size: 7 * u))
                    Text(s.formatted(.number.notation(.compactName))).monospacedDigit()
                }
            }
            .font(.system(size: 9 * u, weight: .medium))
        }
        .foregroundStyle(Color(hexString: "#23262A"))
        .padding(8 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hexString: "#F4F2EA"))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3 * u, topTrailingRadius: 3 * u))
    }
}

nonisolated struct FloppyShape: Shape {
    var corner: CGFloat
    var cut: CGFloat
    func path(in r: CGRect) -> Path {
        var bite = Path()
        bite.addLines([CGPoint(x: r.maxX - cut, y: r.minY - 1), CGPoint(x: r.maxX + 1, y: r.minY - 1), CGPoint(x: r.maxX + 1, y: r.minY + cut)])
        bite.closeSubpath()
        return Path(roundedRect: r, cornerRadius: corner, style: .continuous).subtracting(bite)
    }
}

/// A postcard: the author's face is the stamp, cancelled by the network's postmark.
struct SocialObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170
        VStack(alignment: .leading, spacing: 8 * u) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 1.5 * u) {
                    let name = model.subtitle.nilIfBlank ?? model.siteLabel
                    // User names are one long word: smaller reads better than broken.
                    Text(name).font(.system(size: 11.5 * u, weight: .semibold)).lineLimit(name.contains(" ") ? 2 : 1).minimumScaleFactor(0.7).foregroundStyle(Ink.print)
                    if let h = model.meta.handle, h.trimmingPrefix("@") != model.subtitle.trimmingPrefix("@") { Text(h).font(.system(size: 9 * u)).lineLimit(1).foregroundStyle(Ink.printSoft) }
                }
                Spacer(minLength: 2 * u)
                ZStack(alignment: .topTrailing) {
                    PostageStamp(url: model.meta.avatarURL.flatMap(URL.init(string:)), name: model.subtitle, width: 31 * u)
                    Postmark(text: network, date: model.meta.publishedAt ?? model.createdAt, diameter: 32 * u).offset(x: -19 * u, y: 9 * u)
                }
                .frame(width: 62 * u, height: 40 * u, alignment: .topTrailing)
            }
            Text(text).font(.system(size: 11.5 * u)).lineSpacing(1.5 * u).lineLimit(model.hasCover ? 5 : 11).foregroundStyle(Ink.print)
            if model.hasCover {
                Cover(model: model, width: width) { Ink.paperEdge }
                    .frame(width: width - 20 * u, height: (width - 20 * u) / ObjectMetrics.clamp(model.aspect, 0.8, 1.9))
                    .clipShape(RoundedRectangle(cornerRadius: 2 * u, style: .continuous))
            }
        }
        .padding(10 * u)
        .frame(width: width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 3 * u, style: .continuous).fill(Ink.paper).resting(u))
    }

    private var text: String { model.body.nilIfBlank ?? model.excerpt.nilIfBlank ?? model.title }
    private var network: String { model.meta.network ?? model.siteLabel }
}

public struct PostageStamp: View {
    let url: URL?
    let name: String
    let width: CGFloat
    public init(url: URL?, name: String, width: CGFloat) { self.url = url; self.name = name; self.width = width }

    public var body: some View {
        RemoteImage(url, maxPixel: 200) {
            ZStack {
                Color(Cloth.color(name.unicodeScalars.reduce(3) { ($0 &* 31) &+ Int($1.value) }))
                Text(name.first.map { String($0).uppercased() } ?? "").font(.system(size: width * 0.5, weight: .medium, design: .serif)).foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: width * 0.78, height: width * 0.98)
        .clipped()
        .padding(width * 0.11)
        .background(Color(light: "#FFFFFF", dark: "#E4E6E5"))
        .clipShape(PerforatedEdge(tooth: width * 0.05), style: FillStyle(eoFill: true))
        .shadow(color: .black.opacity(0.2), radius: 0.8, y: 0.6)
    }
}

nonisolated struct PerforatedEdge: Shape {
    var tooth: CGFloat
    func path(in r: CGRect) -> Path {
        guard tooth > 0.05, r.width > tooth, r.height > tooth else { return Path(r) }
        var bites = Path()
        func row(_ length: CGFloat, _ point: (CGFloat) -> CGPoint) {
            let n = max(1, Int((length / (tooth * 2.6)).rounded())), step = length / CGFloat(n)
            for i in 0...n { let c = point(CGFloat(i) * step); bites.addEllipse(in: CGRect(x: c.x - tooth * 0.75, y: c.y - tooth * 0.75, width: tooth * 1.5, height: tooth * 1.5)) }
        }
        row(r.width) { CGPoint(x: r.minX + $0, y: r.minY) }
        row(r.width) { CGPoint(x: r.minX + $0, y: r.maxY) }
        row(r.height) { CGPoint(x: r.minX, y: r.minY + $0) }
        row(r.height) { CGPoint(x: r.maxX, y: r.minY + $0) }
        return Path(r).subtracting(bites)
    }
}

struct Postmark: View {
    let text: String
    let date: Date
    let diameter: CGFloat

    var body: some View {
        let ink = Color(light: "#30383C", dark: "#BFC7C9")
        ZStack {
            Circle().stroke(lineWidth: diameter * 0.03)
            Circle().stroke(lineWidth: diameter * 0.018).padding(diameter * 0.19)
            VStack(spacing: 0) {
                Text(date, format: .dateTime.day()).font(.system(size: diameter * 0.24, weight: .bold)).monospacedDigit()
                Text(date, format: .dateTime.month(.abbreviated)).font(.system(size: diameter * 0.15, weight: .semibold))
            }
            CircularText(text: text, radius: diameter * 0.405, size: diameter * 0.13)
            Waves().stroke(lineWidth: diameter * 0.028).frame(width: diameter * 0.62, height: diameter * 0.44).offset(x: diameter * 0.8)
        }
        .foregroundStyle(ink)
        .frame(width: diameter, height: diameter)
        .rotationEffect(.degrees(-9))
        .opacity(0.72)
        .accessibilityHidden(true)
    }
}

nonisolated struct Waves: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            for i in 0..<4 {
                let y = r.minY + r.height * CGFloat(i) / 3, step = r.width / 4
                p.move(to: CGPoint(x: r.minX, y: y))
                for k in 0..<4 {
                    let x = r.minX + CGFloat(k) * step
                    p.addQuadCurve(to: CGPoint(x: x + step, y: y), control: CGPoint(x: x + step / 2, y: y + (k % 2 == 0 ? -1 : 1) * r.height * 0.13))
                }
            }
        }
    }
}

struct CircularText: View {
    let text: String
    let radius: CGFloat
    let size: CGFloat
    /// Reads left to right along the lower half of the circle.
    var isBottom = false

    var body: some View {
        let chars = Array(text.uppercased().prefix(24))
        let step = min(26, max(11, Double(size) * 0.82 / Double(radius) * 180 / .pi))
        ZStack {
            ForEach(chars.indices, id: \.self) { i in
                Text(String(chars[i])).font(.system(size: size, weight: .bold)).offset(y: isBottom ? radius : -radius)
                    .rotationEffect(.degrees((Double(i) - Double(chars.count - 1) / 2) * step * (isBottom ? -1 : 1)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Manila-style folder: tab with the site, the page peeking out, title on the pocket.
struct LinkObject: View {
    let model: CardModel
    let width: CGFloat

    var body: some View {
        let u = width / 170, h = width * (model.hasCover ? 0.9 : 0.68)
        let base = (model.meta.themeColor.flatMap { HexColor($0) }.flatMap { $0.hsb.s > 0.12 ? $0 : nil } ?? model.palette.first ?? HexColor("#B9BFC0")!).tamed(brightness: 0.50...0.74, saturation: 0...0.42)
        let ink: Color = base.isLight ? Color(hexString: "#1C1F1F") : .white
        let pocket = width * 0.40
        ZStack(alignment: .bottom) {
            FolderBack(tab: CGSize(width: 104 * u, height: 17 * u), corner: 5 * u).fill(Color(base.mixed(with: .black, 0.2)))
            if model.hasCover {
                Cover(model: model, width: width) { Ink.paper }
                    .frame(width: width - 18 * u, height: h - 24 * u - pocket * 0.72)
                    .clipShape(RoundedRectangle(cornerRadius: 2 * u, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 1.5 * u, y: -0.5)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 24 * u)
            } else {
                Rectangle().fill(Ink.paper).frame(width: width - 18 * u, height: 40 * u).frame(maxHeight: .infinity, alignment: .top).padding(.top, 23 * u)
            }
            Text(model.title)
                .font(.system(size: 12.5 * u, weight: .semibold))
                .lineLimit(3)
                .foregroundStyle(ink)
                .padding(EdgeInsets(top: 10 * u, leading: 10 * u, bottom: 8 * u, trailing: 10 * u))
                .frame(width: width, height: pocket, alignment: .topLeading)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 3 * u, bottomLeadingRadius: 5 * u, bottomTrailingRadius: 5 * u, topTrailingRadius: 3 * u, style: .continuous)
                        .fill(Color(base))
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.3)).frame(height: 0.8).padding(.horizontal, 3 * u) }
                        .shadow(color: .black.opacity(0.22), radius: 2 * u, y: -1 * u)
                }
        }
        .frame(width: width, height: h)
        .clipShape(FolderBack(tab: CGSize(width: 104 * u, height: 17 * u), corner: 5 * u))
        .overlay(alignment: .topLeading) {
            HStack(spacing: 4 * u) {
                SiteIcon(url: model.iconURL, name: model.host, size: 11 * u)
                Text(model.host.nilIfBlank ?? model.site).font(.system(size: 9 * u, weight: .medium)).lineLimit(1).foregroundStyle(base.mixed(with: .black, 0.2).isLight ? Color(hexString: "#1C1F1F") : .white)
            }
            .padding(.leading, 8 * u)
            .frame(width: 98 * u, height: 18 * u, alignment: .leading)
        }
        .background(FolderBack(tab: CGSize(width: 104 * u, height: 17 * u), corner: 5 * u).fill(Color(base)).resting(u))
    }
}

nonisolated struct FolderBack: Shape {
    var tab: CGSize
    var corner: CGFloat
    func path(in r: CGRect) -> Path {
        let slope = tab.height * 0.75, c = corner
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY + c))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + tab.width - c, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + tab.width + c * 0.6, y: r.minY + c * 0.6), control: CGPoint(x: r.minX + tab.width, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + tab.width + slope, y: r.minY + tab.height))
            p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY + tab.height))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + tab.height + c), control: CGPoint(x: r.maxX, y: r.minY + tab.height))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}
