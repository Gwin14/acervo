import Foundation

/// A small, forgiving DOM. Enough to read metadata and articles without
/// loading a web view.
public final class HTMLNode {
    public let tag: String
    public var attributes: [String: String]
    public private(set) var children: [HTMLNode] = []
    public private(set) weak var parent: HTMLNode?
    public var text: String

    public var isText: Bool { tag.isEmpty }

    init(tag: String, attributes: [String: String] = [:]) {
        self.tag = tag
        self.attributes = attributes
        self.text = ""
    }

    init(text: String) {
        self.tag = ""
        self.attributes = [:]
        self.text = text
    }

    func append(_ child: HTMLNode) {
        child.parent = self
        children.append(child)
    }

    func removeFromParent() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        self.parent = nil
    }

    public subscript(_ name: String) -> String? { attributes[name] }

    public var classAndID: String {
        ((attributes["class"] ?? "") + " " + (attributes["id"] ?? "")).lowercased()
    }

    public func hasClass(_ name: String) -> Bool {
        guard let c = attributes["class"] else { return false }
        return c.split(whereSeparator: \.isWhitespace).contains { $0 == name }
    }

    /// Depth first, document order, including self.
    public func visit(_ body: (HTMLNode) -> Bool) {
        guard body(self) else { return }
        for child in children { child.visit(body) }
    }

    public func all(_ tags: String...) -> [HTMLNode] {
        var out: [HTMLNode] = []
        visit { if tags.contains($0.tag) { out.append($0) }; return true }
        return out
    }

    public func all(where predicate: (HTMLNode) -> Bool) -> [HTMLNode] {
        var out: [HTMLNode] = []
        visit { if predicate($0) { out.append($0) }; return true }
        return out
    }

    public func first(_ tag: String) -> HTMLNode? { first { $0.tag == tag } }

    public func first(where predicate: (HTMLNode) -> Bool) -> HTMLNode? {
        if predicate(self) { return self }
        for child in children { if let hit = child.first(where: predicate) { return hit } }
        return nil
    }

    public var textContent: String {
        if isText { return text }
        var out = ""
        visit { if $0.isText { out += $0.text }; return $0.tag != "script" && $0.tag != "style" }
        return out
    }

    public var innerText: String { textContent.collapsedWhitespace }
}
