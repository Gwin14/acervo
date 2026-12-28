import Foundation
import SwiftData

@Model
public final class ItemCollection {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var symbol: String
    public var sortIndex: Int
    public var createdAt: Date
    public var updatedAt: Date
    /// Set when the collection fills itself from a rule.
    public var ruleData: Data?

    /// Empty while private. Shared collections live in their own CloudKit zone.
    public var zoneKey: String
    public var shareURLString: String?
    public var isOwnedByMe: Bool
    public var recordSystemFields: Data?
    public var needsUpload: Bool

    public init(id: UUID = UUID(), name: String, symbol: String = "square.stack", sortIndex: Int = 0, rule: SmartRule? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.sortIndex = sortIndex
        self.createdAt = .now
        self.updatedAt = .now
        self.ruleData = rule.flatMap { try? JSONEncoder.acervo.encode($0) }
        self.zoneKey = ""
        self.shareURLString = nil
        self.isOwnedByMe = true
        self.recordSystemFields = nil
        self.needsUpload = true
    }

    public var rule: SmartRule? {
        get { ruleData.flatMap { try? JSONDecoder.acervo.decode(SmartRule.self, from: $0) } }
        set { ruleData = newValue.flatMap { try? JSONEncoder.acervo.encode($0) } }
    }

    public var isSmart: Bool { ruleData != nil }
    public var isShared: Bool { !zoneKey.isEmpty }
    public var shareURL: URL? { shareURLString.flatMap(URL.init(string:)) }

    public func touch() {
        updatedAt = .now
        needsUpload = true
    }
}

/// A saved filter. Every condition that is present must match.
public struct SmartRule: Codable, Sendable, Hashable {
    public var kinds: [ItemKind]
    public var tags: [String]
    public var text: String
    public var host: String
    public var onlyFavorites: Bool
    public var onlyLater: Bool
    public var savedWithinDays: Int?

    public init(kinds: [ItemKind] = [], tags: [String] = [], text: String = "", host: String = "",
                onlyFavorites: Bool = false, onlyLater: Bool = false, savedWithinDays: Int? = nil) {
        self.kinds = kinds
        self.tags = tags
        self.text = text
        self.host = host
        self.onlyFavorites = onlyFavorites
        self.onlyLater = onlyLater
        self.savedWithinDays = savedWithinDays
    }

    public var isEmpty: Bool { self == SmartRule() }

    public func matches(_ item: Item, now: Date = .now) -> Bool {
        if !kinds.isEmpty, !kinds.contains(item.kind) { return false }
        for tag in tags where !item.tagsJoined.contains(JoinedKeys.token(tag.asTag)) { return false }
        if !text.isEmpty {
            for word in text.folded.split(separator: " ") where !item.searchText.contains(word) { return false }
        }
        if !host.isEmpty, !item.host.contains(host.lowercased()) { return false }
        if onlyFavorites, !item.isFavorite { return false }
        if onlyLater, !item.isLater { return false }
        if let savedWithinDays, item.createdAt < now.addingTimeInterval(-Double(savedWithinDays) * 86_400) { return false }
        return true
    }
}
