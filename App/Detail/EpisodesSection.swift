import AcervoDesign
import AcervoKit
import SwiftData
import SwiftUI

/// Latest episodes of a saved podcast, playing right here on the cassette.
struct EpisodesSection: View {
    let item: Item
    let address: URL
    @Environment(AppModel.self) private var app
    @Query private var feeds: [Feed]
    @State private var show: ParsedFeed?
    @State private var failed = false
    @State private var shown = 4
    @State private var wall: ProFeature?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Episódios")
                Spacer()
                if show != nil {
                    Button(isFollowed ? "Seguindo" : "Seguir") { follow() }
                        .buttonStyle(.plain).font(.subheadline.weight(.medium))
                        .foregroundStyle(isFollowed ? AnyShapeStyle(.secondary) : AnyShapeStyle(Ink.accent))
                        .disabled(isFollowed)
                }
            }
            if let show {
                ForEach(Array(playable(show).prefix(shown).enumerated()), id: \.element.guid) { i, e in
                    if i > 0 { Divider() }
                    row(e)
                }
                if playable(show).count > shown {
                    Button("Mostrar mais") { withAnimation(Motion.quick) { shown += 10 } }
                        .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Ink.accent).padding(.top, 8)
                }
            } else if failed {
                Text("Os episódios não carregaram. Confira a conexão.").foregroundStyle(Ink.quiet)
                Button("Tentar de novo") { Task { await load() } }.buttonStyle(.plain).foregroundStyle(Ink.accent).font(.subheadline.weight(.medium))
            } else {
                SkeletonLines(4).padding(.top, 8)
            }
        }
        .task(id: address) { await load() }
        .paywall($wall) { follow() }
    }

    private var isFollowed: Bool { feeds.contains { $0.urlString == address.absoluteString } }
    private func playable(_ f: ParsedFeed) -> [ParsedEntry] { f.entries.filter { $0.audioURL != nil } }

    private func row(_ e: ParsedEntry) -> some View {
        let current = app.player.track?.entryKey == e.guid, playing = current && app.player.isPlaying
        return Button { app.play(e, of: item) } label: {
            HStack(spacing: 14) {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Ink.accent).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.title).fontWeight(current ? .semibold : .regular).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        if e.publishedAt > .distantPast { Text(e.publishedAt, format: .relative(presentation: .named)) }
                        if e.durationSeconds > 0 { Text(Duration.seconds(e.durationSeconds), format: .units(allowed: [.hours, .minutes], width: .narrow)) }
                    }
                    .font(.footnote).foregroundStyle(Ink.quiet).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(playing ? Text("Pausar") : Text("Ouvir"))
    }

    private func load() async {
        failed = false
        do { show = try await FeedFinder().read(address) } catch { if !Task.isCancelled { failed = true } }
    }

    private func follow() {
        guard let show else { return }
        guard app.pro.access.allowsFeed(following: feeds.count) else { wall = .feeds; return }
        app.library.follow(FeedFinder.describe(show, url: address))
        Haptic.success.play()
    }
}
