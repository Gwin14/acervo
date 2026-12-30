import Foundation

/// What the Pro plan opens. `library` is the plan as a whole, with no feature in particular.
public enum ProFeature: String, CaseIterable, Identifiable, Sendable, Hashable {
    case library, collections, smart, sharing, feeds, ask
    public var id: String { rawValue }
}

/// The only place that decides what is free and what is Pro.
///
/// Two promises hold everywhere:
/// 1. Nothing that already exists is ever locked. Limits apply to creating, never to opening, editing or exporting.
/// 2. Joining a collection someone else shares is always free, and it does not count towards the limits.
public struct Access: Equatable, Sendable {
    public static let freeCollections = 3
    public static let freeFeeds = 5
    /// Per calendar month.
    public static let freeQuestions = 5

    public var isPro: Bool
    public init(isPro: Bool) { self.isPro = isPro }

    /// `owned` leaves out smart collections and the ones that belong to other people.
    public func allowsCollection(owned: Int) -> Bool { isPro || owned < Self.freeCollections }
    public var allowsSmartCollection: Bool { isPro }
    public func allowsSharing(isAlreadyShared: Bool) -> Bool { isPro || isAlreadyShared }
    public func allowsFeed(following: Int) -> Bool { isPro || following < Self.freeFeeds }

    /// Nil means there is no limit.
    public func questionsLeft(asked: Int) -> Int? { isPro ? nil : max(0, Self.freeQuestions - asked) }
    public func allowsQuestion(asked: Int) -> Bool { questionsLeft(asked: asked) != 0 }
}

/// Counts the questions answered in the current month. Failed answers are never counted.
public struct QuestionMeter: Codable, Equatable, Sendable {
    public private(set) var month: String
    public private(set) var count: Int

    public init() { month = ""; count = 0 }

    public func asked(on date: Date = .now, calendar: Calendar = .current) -> Int { month == Self.key(date, calendar) ? count : 0 }

    public mutating func add(on date: Date = .now, calendar: Calendar = .current) {
        count = asked(on: date, calendar: calendar) + 1
        month = Self.key(date, calendar)
    }

    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.era, .year, .month], from: date)
        return "\(c.era ?? 0)-\(c.year ?? 0)-\(c.month ?? 0)"
    }
}

extension Library {
    /// Collections that count towards the free limit.
    public var ownedCollectionCount: Int { collections().count { $0.isOwnedByMe && !$0.isSmart } }
}
