import Foundation

/// What an extension hands to the app. Written as a tiny file so saving is
/// instant and survives anything, including the app never having been opened.
public struct Capture: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var url: URL?
    public var text: String?
    public var title: String?
    /// Page source as the person saw it, sent by the Safari extension.
    public var html: String?
    public var selection: String?
    public var imageFile: String?
    public var tags: [String]
    public var collectionID: UUID?
    public var isLater: Bool
    public var remark: String?
    public var createdAt: Date

    public init(id: UUID = UUID(), url: URL? = nil, text: String? = nil, title: String? = nil, html: String? = nil, selection: String? = nil,
                imageFile: String? = nil, tags: [String] = [], collectionID: UUID? = nil, isLater: Bool = false, remark: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.url = url
        self.text = text
        self.title = title
        self.html = html
        self.selection = selection
        self.imageFile = imageFile
        self.tags = tags
        self.collectionID = collectionID
        self.isLater = isLater
        self.remark = remark
        self.createdAt = createdAt
    }

    public var isEmpty: Bool { url == nil && text?.nilIfBlank == nil && imageFile == nil }

    /// Splits pasted or shared text into a link, a link with a comment, or a note.
    public static func from(text: String) -> Capture {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URLNormalizer.firstURL(in: t) {
            if URLNormalizer.isOnlyURL(t) { return Capture(url: url) }
            // "Olha isso https://…" is a link with a remark, a page of text is a note.
            let rest = t.replacingOccurrences(of: url.absoluteString, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.count < 240, URLNormalizer.allURLs(in: t).count == 1 { return Capture(url: url, remark: rest.nilIfBlank) }
        }
        return Capture(text: t)
    }
}

public enum Inbox {
    public static func put(_ capture: Capture, image: Data? = nil) throws {
        var capture = capture
        if let image {
            let name = capture.id.uuidString + ".bin"
            try image.write(to: AppGroup.inbox.appending(path: name), options: .atomic)
            capture.imageFile = name
        }
        let data = try JSONEncoder.acervo.encode(capture)
        try data.write(to: AppGroup.inbox.appending(path: capture.id.uuidString + ".json"), options: .atomic)
        notify()
    }

    public static func pending() -> [Capture] {
        let files = (try? FileManager.default.contentsOfDirectory(at: AppGroup.inbox, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder.acervo.decode(Capture.self, from: $0) } }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public static func image(for capture: Capture) -> Data? {
        capture.imageFile.flatMap { try? Data(contentsOf: AppGroup.inbox.appending(path: $0)) }
    }

    public static func remove(_ capture: Capture) {
        try? FileManager.default.removeItem(at: AppGroup.inbox.appending(path: capture.id.uuidString + ".json"))
        if let f = capture.imageFile { try? FileManager.default.removeItem(at: AppGroup.inbox.appending(path: f)) }
    }

    // MARK: Cross process signal

    static let notificationName = "br.dev.fabiosantos.acervo.inbox"

    static func notify() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init(notificationName as CFString), nil, nil, true)
    }

    /// Emits whenever an extension drops something in the inbox.
    public static var arrivals: AsyncStream<Void> {
        AsyncStream { continuation in
            let box = Unmanaged.passRetained(Box(continuation))
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), box.toOpaque(), { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<Box>.fromOpaque(observer).takeUnretainedValue().continuation.yield()
            }, notificationName as CFString, nil, .deliverImmediately)
            let pointer = UInt(bitPattern: box.toOpaque())
            continuation.onTermination = { _ in
                guard let raw = UnsafeMutableRawPointer(bitPattern: pointer) else { return }
                CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), raw)
                Unmanaged<Box>.fromOpaque(raw).release()
            }
        }
    }

    private final class Box: Sendable {
        let continuation: AsyncStream<Void>.Continuation
        init(_ c: AsyncStream<Void>.Continuation) { continuation = c }
    }
}
