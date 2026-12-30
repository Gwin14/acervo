import AcervoKit
import Observation
import SwiftUI

enum LibraryLayout: String, CaseIterable, Identifiable { case objects, list; var id: String { rawValue } }

enum LibrarySort: String, CaseIterable, Identifiable {
    case newest, oldest, title, recentlyOpened
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .newest: "Mais recentes"
        case .oldest: "Mais antigos"
        case .title: "Título"
        case .recentlyOpened: "Abertos por último"
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: LocalizedStringKey { switch self { case .system: "Automática"; case .light: "Clara"; case .dark: "Escura" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

enum ReaderFace: String, CaseIterable, Identifiable {
    case serif, sans, rounded, mono
    var id: String { rawValue }
    var title: String { switch self { case .serif: "New York"; case .sans: "San Francisco"; case .rounded: "Rounded"; case .mono: "Mono" } }
    var design: Font.Design { switch self { case .serif: .serif; case .sans: .default; case .rounded: .rounded; case .mono: .monospaced } }
}

enum ReaderPaper: String, CaseIterable, Identifiable {
    case automatic, sepia, grey, night
    var id: String { rawValue }
    var title: LocalizedStringKey { switch self { case .automatic: "Automático"; case .sepia: "Sépia"; case .grey: "Cinza"; case .night: "Noite" } }
}

/// Small choices kept in the App Group so extensions see them too.
@Observable
final class Preferences {
    @ObservationIgnored private let store = AppGroup.defaults

    var hasOnboarded: Bool { didSet { store.set(hasOnboarded, forKey: "hasOnboarded") } }
    var layout: LibraryLayout { didSet { store.set(layout.rawValue, forKey: "layout") } }
    var sort: LibrarySort { didSet { store.set(sort.rawValue, forKey: "sort") } }
    /// -1 smaller objects, 0 standard, 1 larger.
    var density: Int { didSet { store.set(density, forKey: "density") } }
    var appearance: Appearance { didSet { store.set(appearance.rawValue, forKey: "appearance") } }
    var autoSummary: Bool { didSet { store.set(autoSummary, forKey: "autoSummary") } }
    var autoTags: Bool { didSet { store.set(autoTags, forKey: "autoTags") } }
    var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    var locks: Bool { didSet { store.set(locks, forKey: "locks") } }
    var readerFace: ReaderFace { didSet { store.set(readerFace.rawValue, forKey: "readerFace") } }
    var readerSize: Double { didSet { store.set(readerSize, forKey: "readerSize") } }
    var readerPaper: ReaderPaper { didSet { store.set(readerPaper.rawValue, forKey: "readerPaper") } }
    var readerWidth: Double { didSet { store.set(readerWidth, forKey: "readerWidth") } }
    var ownerName: String { didSet { store.set(ownerName, forKey: "ownerName") } }
    var showsMenuBar: Bool { didSet { store.set(showsMenuBar, forKey: "showsMenuBar") } }
    var usesHotKey: Bool { didSet { store.set(usesHotKey, forKey: "usesHotKey") } }
    var sawProInvite: Bool { didSet { store.set(sawProInvite, forKey: "sawProInvite") } }
    var reviewAskedAt: Date? { didSet { store.set(reviewAskedAt, forKey: "reviewAskedAt") } }
    var questions: QuestionMeter { didSet { store.set(try? JSONEncoder().encode(questions), forKey: "questions") } }
    let memberSince: Date

    init() {
        let s = AppGroup.defaults
        s.register(defaults: ["autoSummary": true, "autoTags": true, "haptics": true, "readerSize": 19.0, "readerWidth": 680.0, "showsMenuBar": true, "usesHotKey": true])
        hasOnboarded = s.bool(forKey: "hasOnboarded")
        layout = s.string(forKey: "layout").flatMap(LibraryLayout.init) ?? .objects
        sort = s.string(forKey: "sort").flatMap(LibrarySort.init) ?? .newest
        density = s.integer(forKey: "density")
        appearance = s.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        autoSummary = s.bool(forKey: "autoSummary")
        autoTags = s.bool(forKey: "autoTags")
        haptics = s.bool(forKey: "haptics")
        locks = s.bool(forKey: "locks")
        readerFace = s.string(forKey: "readerFace").flatMap(ReaderFace.init) ?? .serif
        readerSize = s.double(forKey: "readerSize")
        readerPaper = s.string(forKey: "readerPaper").flatMap(ReaderPaper.init) ?? .automatic
        readerWidth = s.double(forKey: "readerWidth")
        ownerName = s.string(forKey: "ownerName") ?? ""
        showsMenuBar = s.bool(forKey: "showsMenuBar")
        usesHotKey = s.bool(forKey: "usesHotKey")
        sawProInvite = s.bool(forKey: "sawProInvite")
        reviewAskedAt = s.object(forKey: "reviewAskedAt") as? Date
        questions = s.data(forKey: "questions").flatMap { try? JSONDecoder().decode(QuestionMeter.self, from: $0) } ?? QuestionMeter()
        if let d = s.object(forKey: "memberSince") as? Date { memberSince = d } else { memberSince = .now; s.set(Date.now, forKey: "memberSince") }
    }
}

/// Touch feedback, one per action, silent on devices without an engine.
enum Haptic {
    case stamp, tick, success, warning, soft
    func play() {
        #if os(iOS)
        guard AppModel.shared.preferences.haptics else { return }
        switch self {
        case .stamp: UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 1)
        case .tick: UISelectionFeedbackGenerator().selectionChanged()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .soft: UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        }
        #else
        if self == .stamp || self == .tick { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        #endif
    }
}

extension Preferences {
    /// The size chosen in the reader, grown along with the system's text size.
    func readingSize(_ t: DynamicTypeSize) -> Double {
        let growth: Double = switch t {
        case .xSmall, .small, .medium, .large: 1
        case .xLarge: 1.06
        case .xxLarge: 1.12
        case .xxxLarge: 1.2
        case .accessibility1: 1.35
        case .accessibility2: 1.5
        case .accessibility3: 1.7
        default: 1.9
        }
        return readerSize * growth
    }
}
