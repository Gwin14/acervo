import AcervoKit
import SwiftUI

/// The physical object that stands for an item, at any width.
public struct ObjectView: View {
    let model: CardModel
    let width: CGFloat
    var openness: CGFloat
    var isPlaying: Bool
    var swing: Int

    public init(_ model: CardModel, width: CGFloat, openness: CGFloat = 0, isPlaying: Bool = false, swing: Int = 0) {
        self.model = model; self.width = max(width, 1); self.openness = openness; self.isPlaying = isPlaying; self.swing = swing
    }

    public var body: some View {
        Group {
            switch model.kind {
            case .music: MusicObject(model: model, width: width, openness: openness, isPlaying: isPlaying)
            case .podcast: PodcastObject(model: model, width: width, isPlaying: isPlaying)
            case .book: BookObject(model: model, width: width, openness: openness * 0.42)
            case .movie: MovieObject(model: model, width: width)
            case .video: VideoObject(model: model, width: width)
            case .game: GameObject(model: model, width: width)
            case .product: ProductObject(model: model, width: width, swing: swing)
            case .article: ArticleObject(model: model, width: width)
            case .image: PhotoObject(model: model, width: width)
            case .code: CodeObject(model: model, width: width)
            case .social: SocialObject(model: model, width: width)
            case .note: NoteObject(model: model, width: width)
            case .link: LinkObject(model: model, width: width)
            }
        }
        // Text on objects scales with the object, like ink on paper does.
        .dynamicTypeSize(.large)
    }
}

/// Object plus its label on the shelf.
public struct ObjectCard: View {
    let model: CardModel
    let width: CGFloat
    var isPlaying: Bool
    var hovers: Bool
    var isAway: Bool

    @State private var isHovering = false
    @State private var swing = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ model: CardModel, width: CGFloat, isPlaying: Bool = false, hovers: Bool = true, isAway: Bool = false) {
        self.model = model; self.width = width; self.isPlaying = isPlaying; self.hovers = hovers; self.isAway = isAway
    }

    public var body: some View {
        let lifted = isHovering && !reduceMotion
        VStack(alignment: .leading, spacing: 9) {
            ObjectView(model, width: width, openness: lifted || isPlaying ? 0.5 : 0, isPlaying: isPlaying, swing: swing)
                .opacity(isAway ? 0 : model.isPending ? 0.72 : 1)
                .scaleEffect(lifted ? 1.012 : 1)
                .offset(y: lifted ? -3 : 0)
            if !model.kind.printsOwnTitle {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title).font(.footnote.weight(.medium)).lineLimit(2).foregroundStyle(.primary)
                    if let s = model.subtitle.nilIfBlank ?? model.siteLabel.nilIfBlank { Text(s).font(.caption).lineLimit(1).foregroundStyle(Ink.quiet) }
                }
                .padding(.horizontal, 2)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { on in
            guard hovers else { return }
            withAnimation(Motion.lively) { isHovering = on }
            if on { swing += 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        [model.kind.title, model.title, model.subtitle, model.meta.price ?? "", model.meta.durationText ?? "", model.siteLabel].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
