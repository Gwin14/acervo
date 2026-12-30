import AcervoDesign
import AcervoKit
import SwiftUI

struct Milestone: Identifiable {
    var id: String { label }
    let label: String
    let isEarned: Bool
    let hint: String
}

/// The reader's card: name, number, what the shelves hold, stamps earned.
struct LibraryCardView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = app.library.allItems()
        NavigationStack {
            ScrollView {
                VStack(spacing: 30) {
                    ReaderCard(name: app.preferences.ownerName, since: app.preferences.memberSince, kinds: items.map(\.kind)).frame(maxWidth: 420)
                    counts(items)
                    stamps(items)
                    ShareLink(item: Image(decorative: snapshot(items), scale: 2), preview: SharePreview("Minha carteirinha do Acervo")) { Label("Compartilhar carteirinha", systemImage: "square.and.arrow.up") }.buttonStyle(.glass).controlSize(.large)
                }
                .padding(22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Ink.desk)
            .navigationTitle("Carteirinha")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", systemImage: "checkmark") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 520, height: 680)
        #endif
    }

    private func snapshot(_ items: [Item]) -> CGImage {
        let r = ImageRenderer(content: ReaderCard(name: app.preferences.ownerName, since: app.preferences.memberSince, kinds: items.map(\.kind)).frame(width: 400).padding(24).background(Ink.desk))
        r.scale = 3
        return r.cgImage ?? CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    private func counts(_ items: [Item]) -> some View {
        let groups = Dictionary(grouping: items, by: \.kind).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
        let top = max(1, groups.first?.1 ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle("O que há nas estantes")
            ForEach(groups, id: \.0) { k, n in
                HStack(spacing: 12) {
                    Image(systemName: k.symbol).frame(width: 24).foregroundStyle(Ink.quiet)
                    Text(k.pluralTitle).frame(width: 118, alignment: .leading).lineLimit(1)
                    GeometryReader { g in Capsule().fill(Ink.accentFill).frame(width: max(6, g.size.width * Double(n) / Double(top))) }.frame(height: 8)
                    Text(n.formatted()).monospacedDigit().foregroundStyle(Ink.quiet).frame(minWidth: 28, alignment: .trailing)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stamps(_ items: [Item]) -> some View {
        let kinds = Set(items.map(\.kind)).count, finished = items.count { $0.progress >= 0.97 }, marks = items.reduce(0) { $0 + $1.highlights.count }
        let list = [
            Milestone(label: String(localized: "Primeiro"), isEarned: !items.isEmpty, hint: String(localized: "Guarde um item")),
            Milestone(label: String(localized: "Dez"), isEarned: items.count >= 10, hint: String(localized: "Guarde 10 itens")),
            Milestone(label: String(localized: "Cem"), isEarned: items.count >= 100, hint: String(localized: "Guarde 100 itens")),
            Milestone(label: String(localized: "Curioso"), isEarned: kinds >= 6, hint: String(localized: "Junte 6 tipos")),
            Milestone(label: String(localized: "Leitor"), isEarned: finished >= 5, hint: String(localized: "Termine 5 leituras")),
            Milestone(label: "Pro", isEarned: app.pro.isActive, hint: String(localized: "Apoie com o Pro")),
            Milestone(label: String(localized: "Atento"), isEarned: marks >= 5, hint: String(localized: "Destaque 5 trechos")),
        ]
        return VStack(alignment: .leading, spacing: 16) {
            SectionTitle("Carimbos")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16, alignment: .top)], spacing: 20) {
                ForEach(list) { m in
                    VStack(spacing: 8) {
                        if m.isEarned { DateStamp(date: app.preferences.memberSince, label: m.label, diameter: 88) } else { Circle().strokeBorder(Ink.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])).frame(width: 88, height: 88) }
                        Text(m.isEarned ? m.label : m.hint).font(.caption).foregroundStyle(m.isEarned ? .primary : .secondary).multilineTextAlignment(.center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReaderCard: View {
    let name: String
    let since: Date
    let kinds: [ItemKind]
    var stamped = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text("Acervo").font(.system(size: 26, weight: .bold, design: .serif))
                Spacer()
                Text(number).font(.system(.footnote, design: .monospaced)).foregroundStyle(Ink.printSoft)
            }
            .padding(18)
            Rectangle().fill(Ink.marginRule).frame(height: 1)
            VStack(alignment: .leading, spacing: 0) {
                line(String(localized: "Leitor"), name.nilIfBlank ?? String(localized: "Sem nome"))
                line(String(localized: "Desde"), since.formatted(date: .abbreviated, time: .omitted))
                line(String(localized: "Guardados"), kinds.count.formatted())
                line(String(localized: "Mais guarda"), favorite)
            }
            .padding(.bottom, 14)
        }
        .foregroundStyle(Ink.print)
        .background(Ink.paper)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .bottomTrailing) { if stamped { DateStamp(date: since, label: String(localized: "Leitor"), diameter: 88).padding(14) } }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.paper).resting(1.6))
    }

    private var number: String { String(localized: "Nº \(String(format: "%06d", abs(Int(since.timeIntervalSince1970)) % 1_000_000))", comment: "Library card number") }
    private var favorite: String { Dictionary(grouping: kinds, by: \.self).max { $0.value.count < $1.value.count }?.key.pluralTitle ?? String(localized: "Ainda nada") }

    private func line(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(k).font(.footnote).foregroundStyle(Ink.printSoft).lineLimit(1).minimumScaleFactor(0.75).frame(width: 84, alignment: .leading)
            Text(v).font(.system(.body, design: .serif)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: 38)
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.rule).frame(height: 0.7) }
    }
}
