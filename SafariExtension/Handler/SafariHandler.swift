import AcervoKit
import Foundation
import SafariServices

/// Receives pages from the Safari button and drops them in the inbox.
/// Safari calls this from a background queue, so it must not belong to the main actor.
@objc(SafariHandler)
nonisolated final class SafariHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let message = (context.inputItems.first as? NSExtensionItem)?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let reply = NSExtensionItem()
        reply.userInfo = [SFExtensionMessageKey: answer(message)]
        context.completeRequest(returningItems: [reply])
    }

    private func answer(_ m: [String: Any]) -> [String: Any] {
        switch m["action"] as? String {
        case "shelves":
            return ["shelves": LibrarySnapshot.load().shelves.map { ["id": $0.id.uuidString, "name": $0.name] }]
        case "save":
            guard let url = (m["url"] as? String).flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme) else { return ["ok": false, "why": "address"] }
            let id = (m["id"] as? String).flatMap(UUID.init) ?? UUID()
            let capture = Capture(id: id, url: url, title: (m["title"] as? String)?.nilIfBlank, html: (m["html"] as? String)?.nilIfBlank, selection: (m["selection"] as? String)?.nilIfBlank,
                                  collectionID: (m["shelf"] as? String).flatMap(UUID.init), isLater: m["later"] as? Bool ?? false, remark: (m["note"] as? String)?.nilIfBlank)
            do { try Inbox.put(capture) } catch { return ["ok": false, "why": "disk"] }
            let kind = MetadataService.shared.guess(url).kind ?? .link
            return ["ok": true, "id": id.uuidString, "kind": kind.pluralTitle]
        default:
            return ["ok": false, "why": "action"]
        }
    }
}
