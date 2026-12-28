import CoreGraphics
import Foundation
import FoundationModels
import NaturalLanguage
import Vision

/// What the on-device model writes about an item.
@Generable
struct ItemInsight {
    @Guide(description: "What this is about and why it matters, one or two plain sentences, at most 45 words. No introductions such as 'this article'.")
    var summary: String
    @Guide(description: "Short lowercase topic tags of one or two words. Specific subjects, never generic words such as 'article', 'video' or the site name.", .count(3...5))
    var tags: [String]
}

@Generable
enum KindChoice: String, CaseIterable {
    case music, podcast, book, video, movie, game, product, article, image, code, social, link
}

@Generable
struct KindAnswer {
    @Guide(description: "What the page is mainly about. Use link when nothing else clearly fits, such as a company home page or a tool.")
    var kind: KindChoice
}

@Generable
struct ImageInsight {
    @Guide(description: "A short title for the picture, at most 6 words")
    var title: String
    @Guide(description: "What the picture shows, one sentence")
    var summary: String
    @Guide(description: "Lowercase tags for the subject, style and setting", .count(3...5))
    var tags: [String]
}

public struct Insight: Sendable {
    public var title: String?
    public var summary: String?
    public var tags: [String]
    public var kind: ItemKind?
    public var recognizedText: String?
}

/// A plain copy of an item the model can read off the main actor.
public struct ItemDigest: Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String
    public var subtitle: String
    public var site: String
    public var text: String
    public var tags: [String]

    @MainActor
    public init(_ item: Item, article: ReaderDocument? = nil) {
        id = item.id
        kind = item.kind
        title = item.displayTitle
        subtitle = item.subtitle
        site = item.siteName.isEmpty ? item.host : item.siteName
        tags = item.tags
        text = [article?.plainText ?? item.excerpt, item.body, item.remark, item.meta.recognizedText ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func prompt(limit: Int) -> String {
        """
        Type: \(kind.rawValue)
        Title: \(title)
        By: \(subtitle)
        Site: \(site)
        Content:
        \(text.truncated(to: limit))
        """
    }
}

public enum Intelligence {
    public enum Availability: Sendable, Equatable { case ready, turnedOff, downloading, unsupported }

    public static var availability: Availability {
        switch SystemLanguageModel.default.availability {
        case .available: .ready
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable(.modelNotReady): .downloading
        case .unavailable: .unsupported
        }
    }

    public static var isReady: Bool { availability == .ready }

    /// Name of the language answers must use, in English for the prompt.
    static var language: String {
        let code = Locale.preferredLanguages.first.map { Locale(identifier: $0) } ?? .current
        guard SystemLanguageModel.default.supportsLocale(code) else { return "English" }
        return Locale(identifier: "en_US").localizedString(forIdentifier: code.identifier) ?? "English"
    }

    /// Characters that fit the context window next to instructions and answer.
    static var contentLimit: Int { max(4_000, (SystemLanguageModel.default.contextSize - 1_400) * 3) }

    private static func session(_ instructions: String) -> LanguageModelSession {
        // Summaries transform text the person saved, so the permissive guardrail applies.
        LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations), instructions: instructions)
    }

    // MARK: Insight

    /// Keeps subjects. Years, counts and durations are facts, and facts already have their own fields.
    static func topics(_ raw: [String], names: String = "") -> [String] {
        raw.map { mend($0.asTag, from: names) }.filter { $0.count > 1 && $0.count < 30 && $0.first?.isNumber == false && $0.split(separator: " ").count <= 3 }.uniqued()
    }

    /// The model sometimes misspells a name that is written right there in the title. The title wins.
    static func mend(_ tag: String, from names: String) -> String {
        let words = names.asTag.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init), size = tag.split(separator: " ").count
        guard tag.count >= 5, size > 0, words.count >= size, !names.folded.contains(tag.folded) else { return tag }
        let allowed = tag.count >= 14 ? 2 : 1
        return (0...(words.count - size)).lazy.map { words[$0..<($0 + size)].joined(separator: " ") }.first { distance($0.folded, tag.folded) <= allowed } ?? tag
    }

    /// Edits needed to turn one word into the other.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) < 3 else { return 3 }
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let cost = min(corner + (a[i] == b[j] ? 0 : 1), row[j] + 1, row[j + 1] + 1)
                corner = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[b.count]
    }

    public static func insight(for digest: ItemDigest, wantsKind: Bool, image: CGImage? = nil) async -> Insight {
        var out = Insight(tags: [])
        if digest.kind == .image, let image {
            out.recognizedText = await recognizeText(in: image)
            if isReady, #available(iOS 27.0, macOS 27.0, *), let seen = try? await describe(image) {
                out.title = digest.title.isEmpty || digest.title == String(localized: "Sem título") ? seen.title : nil
                out.summary = seen.summary
                out.tags = topics(seen.tags)
                return out
            }
            out.tags = await classify(image)
            return out
        }

        let hasSubstance = digest.text.count > 60 || digest.title.count > 12
        guard hasSubstance else { return out }
        if isReady {
            let instructions = "You catalog a personal library. Write in \(language). Be concrete and neutral. Use only facts present in the text."
            if let r = try? await session(instructions).respond(to: digest.prompt(limit: contentLimit) + "\n\nWrite the summary and the tags in \(language), even when the content is in another language.", generating: ItemInsight.self, options: GenerationOptions(temperature: 0.3)) {
                out.summary = r.content.summary.nilIfBlank
                out.tags = topics(r.content.tags, names: digest.title + " " + digest.subtitle)
            }
            if wantsKind, let r = try? await session("Classify a saved web page.").respond(to: digest.prompt(limit: 1_200), generating: KindAnswer.self, options: GenerationOptions(temperature: 0)) {
                out.kind = ItemKind(rawValue: r.content.kind.rawValue)
            }
        }
        if out.tags.isEmpty { out.tags = keywords(in: digest.title + ". " + digest.text) }
        if out.summary == nil { out.summary = extractiveSummary(digest.text) }
        return out
    }

    @available(iOS 27.0, macOS 27.0, *)
    private static func describe(_ image: CGImage) async throws -> ImageInsight {
        let s = LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations), instructions: "You catalog pictures in a personal library. Write in \(language).")
        return try await s.respond(generating: ImageInsight.self) {
            "Describe this picture."
            Attachment(image)
        }.content
    }

    public static func recognizeText(in image: CGImage) async -> String? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        guard let found = try? await request.perform(on: image) else { return nil }
        return found.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n").nilIfBlank
    }

    static func classify(_ image: CGImage) async -> [String] {
        guard let found = try? await ClassifyImageRequest().perform(on: image) else { return [] }
        return found.filter { $0.confidence > 0.55 }.prefix(3).map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    // MARK: Without Apple Intelligence

    /// Names and frequent nouns, so tags exist on every device.
    public static func keywords(in text: String, limit: Int = 4) -> [String] {
        let sample = text.truncated(to: 6_000)
        guard sample.count > 20 else { return [] }
        var scores: [String: Double] = [:]
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass, .lemma])
        tagger.string = sample
        tagger.enumerateTags(in: sample.startIndex..<sample.endIndex, unit: .word, scheme: .nameTypeOrLexicalClass, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            guard let tag else { return true }
            let word = String(sample[range])
            switch tag {
            case .personalName, .placeName, .organizationName:
                if word.count > 2, word.count < 28 { scores[word.asTag, default: 0] += 1.6 }
            case .noun:
                let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue ?? word
                if lemma.count > 4 { scores[lemma.asTag, default: 0] += 1 }
            default: break
            }
            return true
        }
        return scores.filter { $0.value >= 2 }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(limit).map(\.key)
    }

    static func extractiveSummary(_ text: String) -> String? {
        guard text.count > 240 else { return nil }
        let tokenizer = NLTokenizer(unit: .sentence)
        let sample = text.truncated(to: 4_000)
        tokenizer.string = sample
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: sample.startIndex..<sample.endIndex) { r, _ in
            let s = sample[r].trimmingCharacters(in: .whitespacesAndNewlines)
            if s.count > 40 { sentences.append(s) }
            return sentences.count < 2
        }
        return sentences.first.map { $0.count < 140 && sentences.count > 1 ? $0 + " " + sentences[1] : $0 }?.truncated(to: 280)
    }

    // MARK: Questions

    /// A conversation about one item. Keep the instance alive between questions.
    public static func conversation(about digest: ItemDigest) -> LanguageModelSession {
        session("""
        You answer questions about one item from the person's library, using the content below. \
        If the content does not contain the answer, say so in one sentence and then share what you know, making clear it is general knowledge. \
        Answer in \(language), in plain text, short and direct.

        \(digest.prompt(limit: contentLimit))
        """)
    }

    /// Answers from several items. `[n]` marks point to the sources.
    public static func answer(_ question: String, from items: [ItemDigest]) -> LanguageModelSession.ResponseStream<String> {
        let share = max(500, contentLimit / max(items.count, 1))
        let sources = items.enumerated().map { "[\($0.offset + 1)] \($0.element.prompt(limit: min(share, 1_800)))" }.joined(separator: "\n\n")
        let s = session("""
        You help a person recall things they saved. Use only the saved items below. Mention the items that support the answer with their number in brackets, like [1]. \
        If none of them helps, say you found nothing about it. Answer in \(language), plain text, at most 90 words.
        """)
        return s.streamResponse(to: "Saved items:\n\(sources)\n\nQuestion: \(question)", options: GenerationOptions(temperature: 0.3))
    }
}

extension Library {
    /// Adds summary, tags and, when unsure, the kind. Never touches what the person wrote.
    public func learn(about item: Item, addsTags: Bool = true, addsSummary: Bool = true) async {
        let id = item.id
        let digest = ItemDigest(item, article: ArticleStore.load(id))
        let wantsKind = item.kind == .link && !item.kindIsManual
        let isImage = item.kind == .image
        let insight = await Self.insight(digest, wantsKind: wantsKind, imageID: isImage ? id : nil)
        guard let item = self.item(id) else { return }
        if addsSummary, item.summary.isEmpty, let s = insight.summary { item.summary = s }
        if addsTags { item.tags = Array((item.tags + insight.tags).uniqued().prefix(max(item.tags.count, 6))) }
        if let t = insight.title, item.title.isEmpty { item.title = t }
        if wantsKind, let k = insight.kind, k != .link, k != .image { item.kind = k }
        if let text = insight.recognizedText { var m = item.meta; m.recognizedText = text.truncated(to: 4_000); item.meta = m }
        commit(item)
    }

    @concurrent
    private static func insight(_ digest: ItemDigest, wantsKind: Bool, imageID: UUID?) async -> Insight {
        let image = imageID.flatMap { CoverImage.downsample(CoverStore.url(for: $0), maxPixel: 1024) }
        return await Intelligence.insight(for: digest, wantsKind: wantsKind, image: image)
    }
}

extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0.folded).inserted }
    }
}
