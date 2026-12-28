import AcervoDesign
import AcervoKit
import SwiftUI

/// The field itself. On iPhone it stays under the title, elsewhere it sits in the toolbar.
struct LibrarySearchField: ViewModifier {
    @Environment(AppModel.self) private var app
    @AppStorage("search.recent") private var recentJoined = ""

    private var placement: SearchFieldPlacement {
        #if os(iOS)
        if app.router.isCompact { return .navigationBarDrawer(displayMode: .always) }
        #endif
        return .automatic
    }

    func body(content: Content) -> some View {
        @Bindable var router = app.router
        content
            .searchable(text: $router.searchText, placement: placement, prompt: "Título, tag, cor, trecho")
            .onSubmit(of: .search) {
                guard let q = router.searchText.nilIfBlank else { return }
                recentJoined = JoinedKeys.join(([q] + JoinedKeys.split(recentJoined).filter { $0.folded != q.folded }).prefix(6))
            }
    }
}

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.isCovered) private var isCovered
    @State private var results: [Item] = []
    @State private var width: CGFloat = 0
    @AppStorage("search.recent") private var recentJoined = ""

    private static let colors: [(String, String, String)] = [("vermelho", "#B5413A", "Vermelho"), ("laranja", "#CF7F34", "Laranja"), ("amarelo", "#D9B53B", "Amarelo"), ("verde", "#3E8A63", "Verde"), ("azul", "#3B6FA3", "Azul"), ("roxo", "#6F5694", "Roxo"), ("rosa", "#C27391", "Rosa"), ("marrom", "#7B5740", "Marrom"), ("preto", "#1E2020", "Preto"), ("branco", "#F4F4F2", "Branco")]

    var body: some View {
        let router = app.router
        let margin: CGFloat = app.router.isCompact ? 16 : 28
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if router.searchText.nilIfBlank == nil { suggestions } else {
                    if Intelligence.isReady, router.searchText.split(separator: " ").count > 2 {
                        Button { router.sheet = .ask(nil) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "text.bubble").font(.title3).foregroundStyle(Ink.accent)
                                VStack(alignment: .leading, spacing: 2) { Text("Perguntar ao acervo").font(.headline); Text(router.searchText).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) }
                                Spacer()
                            }
                            .padding(16).background(Ink.panel, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                    if results.isEmpty { EmptyShelf(kind: .note, title: String(localized: "Nada com “\(router.searchText)”"), message: String(localized: "A busca olha títulos, textos, tags, notas, cores e até o que está escrito nas imagens.")) {
                        Button("Procurar nos catálogos") { app.router.openCatalog(text: router.searchText) }.buttonStyle(.glass).controlSize(.large)
                    }.padding(.top, 30) } else if width > 0 {
                        Masonry(items: results, width: width - margin * 2, columns: max(1, Int((width - 32) / (width > 700 ? 206 : 172) + 0.3)), spacing: 18)
                    }
                }
            }
            .padding(margin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fadesUnderToolbar()
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Ink.desk.ignoresSafeArea())
        .pageTitle(String(localized: "Buscar"))
        .largeTitle()
        // The field stays in the toolbar while a result is open. Typing in it goes back to the results.
        .onChange(of: router.searchText) { if isCovered { router.popToRoot() } }
        .task(id: router.searchText) {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            results = app.library.search(router.searchText)
        }
    }

    @ViewBuilder private var suggestions: some View {
        let recent = JoinedKeys.split(recentJoined)
        if !recent.isEmpty {
            block("Buscas recentes") { FlowLayout { ForEach(recent, id: \.self) { r in pill(r, "clock.arrow.circlepath") { app.router.searchText = r } } } }
        }
        block("Tipos") {
            let present = Set(app.library.allItems().map(\.kindRaw))
            FlowLayout { ForEach(ItemKind.allCases.filter { present.isEmpty || present.contains($0.rawValue) }) { k in pill(k.pluralTitle, k.symbol) { app.router.show(.kind(k)) } } }
        }
        block("Cores das capas") {
            FlowLayout(spacing: 12) {
                ForEach(Self.colors, id: \.0) { c in
                    Button { app.router.searchText = c.0 } label: { Circle().fill(Color(HexColor(c.1)!)).frame(width: 38, height: 38).overlay(Circle().strokeBorder(.primary.opacity(0.14), lineWidth: 1)).frame(width: 44, height: 44) }.buttonStyle(PressStyle(scale: 0.9)).accessibilityLabel(Text(c.2))
                }
            }
        }
        let tags = app.library.tagCounts().prefix(18).map(\.tag)
        if !tags.isEmpty { block("Tags") { FlowLayout { ForEach(tags, id: \.self) { t in pill(t, nil) { app.router.show(.tag(t)) } } } } }
    }

    private func block(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { SectionTitle(title); content() }
    }

    private func pill(_ t: String, _ symbol: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Chip(t, symbol: symbol) }.buttonStyle(PressStyle())
    }
}
