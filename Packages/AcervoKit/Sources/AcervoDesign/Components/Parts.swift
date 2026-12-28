import AcervoKit
import SwiftUI

/// Wraps children onto new lines, for tags and collections.
public nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat
    public init(spacing: CGFloat = 8) { self.spacing = spacing }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            var s = v.sizeThatFits(.unspecified)
            s.width = min(s.width, width)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            frames.append(CGRect(x: x, y: y, width: s.width, height: s.height))
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return (frames, CGSize(width: widest, height: y + line))
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { rows(proposal.width ?? .infinity, subviews).size }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = rows(bounds.width, subviews)
        for (v, f) in zip(subviews, r.frames) { v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size)) }
    }
}

public struct Chip: View {
    let title: String
    let symbol: String?
    let isOn: Bool
    public init(_ title: String, symbol: String? = nil, isOn: Bool = false) { self.title = title; self.symbol = symbol; self.isOn = isOn }

    public var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 13)
        .frame(minHeight: 34)
        .background(isOn ? AnyShapeStyle(Ink.accentFill) : AnyShapeStyle(Ink.veil), in: Capsule())
        .overlay { if !isOn { Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 1) } }
        .contentShape(Capsule())
    }
}

/// Empty screens show the object that would live there, faded like an unprinted sample.
public struct EmptyShelf<Actions: View>: View {
    let kind: ItemKind
    let title: String
    let message: String
    let actions: Actions

    public init(kind: ItemKind = .article, title: String, message: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.kind = kind; self.title = title; self.message = message; self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 20) {
            ZStack {
                outline(.book, 84).rotationEffect(.degrees(-7)).offset(x: -52, y: 6)
                outline(kind == .book ? .music : kind, 96).rotationEffect(.degrees(5)).offset(x: 40)
            }
            .frame(height: 150)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Text(message).font(.subheadline).foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
            }
            .frame(maxWidth: 320)
            actions
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }

    private func outline(_ k: ItemKind, _ w: CGFloat) -> some View {
        ObjectView(CardModel(kind: k, title: " "), width: w).compositingGroup().grayscale(1).opacity(0.28)
    }
}

public struct SkeletonLines: View {
    let count: Int
    public init(_ count: Int = 3) { self.count = count }
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.10)).frame(height: 12)
                    .frame(maxWidth: i == count - 1 ? 190 : .infinity, alignment: .leading)
            }
        }
        .opacity(dim ? 0.45 : 1)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true } } }
        .accessibilityLabel(Text("Carregando"))
    }
}

/// The desk takes a hint of colour from the object resting on it.
public struct AmbientDesk: View {
    let tint: HexColor?
    @Environment(\.colorScheme) private var scheme
    public init(_ tint: HexColor?) { self.tint = tint }

    public var body: some View {
        let base = scheme == .dark ? HexColor("#121414")! : HexColor("#F1F2F2")!
        if let tint {
            let tamed = scheme == .dark ? tint.tamed(brightness: 0.16...0.34, saturation: 0...0.5) : tint.tamed(brightness: 0.86...0.95, saturation: 0...0.3)
            Color(base.mixed(with: tamed, scheme == .dark ? 0.55 : 0.6))
        } else {
            Ink.desk
        }
    }
}
