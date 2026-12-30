import AcervoDesign
import AcervoKit
import FoundationModels
import SwiftUI

/// A conversation about one item, or about everything saved.
struct AskView: View {
    let itemID: UUID?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var turns: [Turn] = []
    @State private var session: LanguageModelSession?
    @State private var isAnswering = false
    @FocusState private var focused: Bool
    @State private var wall: ProFeature?
    @State private var waiting: String?

    struct Turn: Identifiable { let id = UUID(); var question: String; var answer = ""; var sources: [UUID] = []; var failed = false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let item = itemID.flatMap(app.library.item) {
                        HStack(spacing: 14) {
                            ObjectThumb(CardModel(item), side: 60)
                            VStack(alignment: .leading, spacing: 2) { Text(item.displayTitle).font(.headline).lineLimit(2); Text(item.subtitle.nilIfBlank ?? item.siteName).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) }
                        }
                    }
                    if Intelligence.availability != .ready { unavailable } else if turns.isEmpty { starters }
                    ForEach(turns) { t in TurnView(turn: t) { id in dismiss(); app.router.push(.item(id)) } }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(turns.isEmpty ? .top : .bottom)
            .background(Ink.desk)
            .safeAreaInset(edge: .bottom) { if Intelligence.isReady { field } }
            .navigationTitle(itemID == nil ? "Perguntar ao acervo" : "Perguntar")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar", systemImage: "xmark") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 520, height: 600)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .paywall($wall) { if let q = waiting { ask(q) } }
        .task {
            if let item = itemID.flatMap(app.library.item) { session = Intelligence.conversation(about: ItemDigest(item, article: ArticleStore.load(item.id))); session?.prewarm() }
            if itemID == nil, let q = app.router.searchText.nilIfBlank, q.split(separator: " ").count > 2, Intelligence.isReady { ask(q) } else if Intelligence.isReady { focused = true }
        }
    }

    /// Nil without a limit. Shown quietly, so the limit never comes as a surprise.
    private var left: Int? { app.pro.access.questionsLeft(asked: app.preferences.questions.asked()) }

    private var field: some View {
        VStack(spacing: 8) {
            if let left { Text(left == 0 ? "Suas perguntas grátis voltam no mês que vem" : "\(left) perguntas grátis neste mês").font(.caption).foregroundStyle(Ink.quiet).contentTransition(.numericText()) }
            composer
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Escreva sua pergunta", text: $question, axis: .vertical).textFieldStyle(.plain).lineLimit(1...5).focused($focused).onSubmit { ask(question) }.padding(.vertical, 12).padding(.leading, 18)
            Button { ask(question) } label: { Image(systemName: "arrow.up").font(.headline).foregroundStyle(.white).frame(width: 34, height: 34).background(Ink.accentFill, in: Circle()) }
                .buttonStyle(PressStyle(scale: 0.92)).disabled(question.nilIfBlank == nil || isAnswering).opacity(question.nilIfBlank == nil ? 0.4 : 1).padding(6).accessibilityLabel(Text("Perguntar"))
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 23))
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    @ViewBuilder private var starters: some View {
        let ideas = itemID == nil ? [String(localized: "O que guardei sobre design?"), String(localized: "Que filme eu queria ver?"), String(localized: "Quais receitas eu tenho?")] : [String(localized: "Quais são os pontos principais?"), String(localized: "Vale o meu tempo?"), String(localized: "Explique como se eu fosse iniciante")]
        VStack(alignment: .leading, spacing: 10) {
            Text(itemID == nil ? "A resposta sai só do que você guardou, neste aparelho." : "O modelo leu este item e responde aqui mesmo, sem enviar nada.").font(.subheadline).foregroundStyle(Ink.quiet).padding(.bottom, 4)
            ForEach(ideas, id: \.self) { i in Button { ask(i) } label: { Chip(i) }.buttonStyle(PressStyle()) }
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Intelligence.availability == .unsupported ? "Perguntas precisam da Apple Intelligence" : Intelligence.availability == .downloading ? "O modelo ainda está sendo baixado" : "A Apple Intelligence está desligada").font(.headline)
            Text(Intelligence.availability == .unsupported ? "Este aparelho não tem suporte. Resumos simples e tags continuam funcionando." : Intelligence.availability == .downloading ? "Isso acontece uma vez. Tente de novo em alguns minutos." : "Ligue em Ajustes, Apple Intelligence e Siri. O Acervo usa o modelo do próprio aparelho.").foregroundStyle(Ink.quiet)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Ink.panel, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    }

    private func ask(_ text: String) {
        guard let q = text.nilIfBlank, !isAnswering else { return }
        guard app.pro.access.allowsQuestion(asked: app.preferences.questions.asked()) else { waiting = q; focused = false; wall = .ask; return }
        waiting = nil
        question = ""
        isAnswering = true
        withAnimation(Motion.settle) { turns.append(Turn(question: q)) }
        let i = turns.count - 1
        Task {
            defer { isAnswering = false }
            do {
                if itemID == nil {
                    let hits = app.library.related(to: q)
                    turns[i].sources = hits.map(\.id)
                    guard !hits.isEmpty else { turns[i].answer = String(localized: "Não encontrei nada guardado sobre isso."); return }
                    for try await part in Intelligence.answer(q, from: hits.map { ItemDigest($0, article: ArticleStore.load($0.id)) }) { turns[i].answer = part.content }
                } else if let session {
                    for try await part in session.streamResponse(to: q) { turns[i].answer = part.content }
                }
                // Only what was answered counts.
                withAnimation(Motion.quick) { app.preferences.questions.add() }
            } catch {
                turns[i].failed = true
                turns[i].answer = String(localized: "Não consegui responder a esta. Tente com outras palavras.")
            }
        }
    }
}

private struct TurnView: View {
    let turn: AskView.Turn
    let open: (UUID) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(turn.question).font(.headline)
            if turn.answer.isEmpty { SkeletonLines(3) } else {
                Text(LocalizedStringKey(turn.answer)).lineSpacing(4).textSelection(.enabled).foregroundStyle(turn.failed ? .secondary : .primary)
                let cited = citations
                if !cited.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(cited, id: \.1.id) { n, item in
                                Button { open(item.id) } label: {
                                    VStack(spacing: 6) { ObjectThumb(CardModel(item), side: 84); Text("\(n). \(item.displayTitle)").font(.caption).lineLimit(2).multilineTextAlignment(.center).frame(width: 96) }
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private var citations: [(Int, Item)] {
        turn.sources.enumerated().compactMap { i, id in turn.answer.contains("[\(i + 1)]") ? app.library.item(id).map { (i + 1, $0) } : nil }
    }
}
