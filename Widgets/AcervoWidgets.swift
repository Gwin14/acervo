import AcervoDesign
import AcervoKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct AcervoWidgetBundle: WidgetBundle {
    var body: some Widget {
        RecentWidget()
        RediscoverWidget()
        LaterWidget()
        #if os(iOS)
        PasteControl()
        #endif
    }
}

struct ShelfEntry: TimelineEntry {
    let date: Date
    let items: [LibrarySnapshot.Entry]
    var total = 0
}

struct ShelfProvider: TimelineProvider {
    enum Source { case recent, rediscover, later }
    let source: Source

    private func items() -> [LibrarySnapshot.Entry] {
        let s = LibrarySnapshot.load()
        return switch source { case .recent: s.recent; case .rediscover: s.rediscover; case .later: s.later }
    }

    static let sample: [LibrarySnapshot.Entry] = [
        sample(1, .music, "Samba Esquema Novo", "Jorge Ben", "#1D6A4B"), sample(2, .book, String(localized: "Grande Sertão"), String(localized: "Guimarães Rosa"), "#A6452F"),
        sample(3, .movie, String(localized: "Noite Americana"), "1973", "#24506B"), sample(4, .article, String(localized: "A cidade que guardava todos os livros do mundo"), String(localized: "Revista"), "#E8E6DF"),
    ]
    private static func sample(_ n: Int, _ k: ItemKind, _ t: String, _ s: String, _ c: String) -> LibrarySnapshot.Entry {
        LibrarySnapshot.Entry(id: UUID(uuidString: "00000000-0000-0000-0000-00000000020\(n)")!, kind: k, title: t, subtitle: s, palette: [HexColor(c)!])
    }

    func placeholder(in context: Context) -> ShelfEntry { ShelfEntry(date: .now, items: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (ShelfEntry) -> Void) {
        let i = items()
        completion(ShelfEntry(date: .now, items: i.isEmpty && context.isPreview ? Self.sample : i))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShelfEntry>) -> Void) {
        let all = items()
        guard source == .rediscover, all.count > 1 else { completion(Timeline(entries: [ShelfEntry(date: .now, items: all)], policy: .never)); return }
        // One memory at a time, changing every four hours.
        let entries = (0..<min(6, all.count)).map { n in ShelfEntry(date: .now.addingTimeInterval(Double(n) * 14_400), items: Array(all[n...] + all[..<n])) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct FittedObject: View {
    let entry: LibrarySnapshot.Entry
    var width: CGFloat, height: CGFloat
    var body: some View {
        let card = CardModel(entry), ratio = ObjectMetrics.ratio(card)
        let w = min(width, height / max(0.3, ratio))
        // Drawn at a readable size, then scaled, so small widgets keep the details.
        let base = max(w, 130)
        ObjectView(card, width: base).environment(\.readsCoversInPlace, true).frame(width: base, height: base * ratio).scaleEffect(w / base).frame(width: w, height: w * ratio)
    }
}

struct ShelfView: View {
    let entry: ShelfEntry
    let empty: LocalizedStringKey
    var link: String?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if entry.items.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
            } else {
                switch family {
                #if os(iOS)
                case .accessoryRectangular: accessory
                case .accessoryInline: Label(entry.items[0].title, systemImage: entry.items[0].kind.symbol)
                #endif
                case .systemSmall: single
                case .systemMedium: row(3)
                default: grid
                }
            }
        }
        .containerBackground(for: .widget) { Ink.desk }
        .widgetURL(URL(string: link ?? entry.items.first.map { "acervo://item/\($0.id.uuidString)" } ?? "acervo://add"))
    }

    private var single: some View {
        GeometryReader { g in FittedObject(entry: entry.items[0], width: g.size.width * 0.92, height: g.size.height * 0.92).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }

    private func row(_ n: Int) -> some View {
        GeometryReader { g in
            HStack(spacing: 14) {
                ForEach(entry.items.prefix(n)) { i in
                    Link(destination: URL(string: "acervo://item/\(i.id.uuidString)")!) { FittedObject(entry: i, width: (g.size.width - 28) / CGFloat(n), height: g.size.height * 0.94).frame(maxWidth: .infinity, maxHeight: .infinity) }.accessibilityLabel(Text(i.title))
                }
            }
        }
    }

    private var grid: some View {
        GeometryReader { g in
            let columns = family == .systemExtraLarge ? 4 : 2, cell = (g.size.width - CGFloat(columns - 1) * 14) / CGFloat(columns), rows = 2
            VStack(spacing: 14) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 14) {
                        ForEach(entry.items.dropFirst(r * columns).prefix(columns)) { i in
                            Link(destination: URL(string: "acervo://item/\(i.id.uuidString)")!) { FittedObject(entry: i, width: cell, height: (g.size.height - 14) / 2).frame(width: cell, height: (g.size.height - 14) / 2) }.accessibilityLabel(Text(i.title))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var accessory: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.items[0].kind.symbol).font(.title3)
            VStack(alignment: .leading) { Text(entry.items[0].title).font(.headline).lineLimit(2); Text(entry.items[0].subtitle).font(.caption).lineLimit(1) }
            Spacer(minLength: 0)
        }
    }
}

struct RecentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "recent", provider: ShelfProvider(source: .recent)) { ShelfView(entry: $0, empty: "Guarde algo e ele aparece aqui") }
            .configurationDisplayName("Recentes")
            .description("As últimas coisas que você guardou.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct RediscoverWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "rediscover", provider: ShelfProvider(source: .rediscover)) { ShelfView(entry: $0, empty: "Suas lembranças aparecem aqui") }
            .configurationDisplayName("Redescobrir")
            .description("Algo que você guardou há um tempo, trocando ao longo do dia.")
            .supportedFamilies([.systemSmall, .systemLarge])
    }
}

struct LaterWidget: Widget {
    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium]
        #endif
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "later", provider: ShelfProvider(source: .later)) { ShelfView(entry: $0, empty: "Sua fila está vazia") }
            .configurationDisplayName("Para depois")
            .description("O próximo da fila.")
            .supportedFamilies(families)
    }
}

#if os(iOS)
/// Button for Control Center, the Lock Screen and the Action button.
struct PasteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "br.dev.fabiosantos.acervo.paste") {
            ControlWidgetButton(action: PasteIntoLibraryIntent()) { Label("Guardar cópia", systemImage: "books.vertical.fill") }
        }
        .displayName("Guardar o que copiei")
        .description("Guarda na biblioteca o que está copiado.")
    }
}
#endif
