import Foundation

/// Files shared by the app and its extensions.
public enum AppGroup {
    public static let identifier = "group.br.dev.fabiosantos.acervo"
    public static let cloudContainer = "iCloud.br.dev.fabiosantos.acervo"

    public static let root: URL = {
        let fm = FileManager.default
        let base: URL
        if let override = ProcessInfo.processInfo.environment["ACERVO_HOME"] {
            base = URL(filePath: override, directoryHint: .isDirectory)
        } else if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            base = group.appending(path: "Acervo", directoryHint: .isDirectory)
        } else {
            base = URL.applicationSupportDirectory.appending(path: "Acervo", directoryHint: .isDirectory)
        }
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    public static func directory(_ name: String) -> URL {
        let url = root.appending(path: name, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static var storeURL: URL { directory("Store").appending(path: "Acervo.store") }
    public static var inbox: URL { directory("Inbox") }
    public static var covers: URL { directory("Covers") }
    public static var articles: URL { directory("Articles") }
    public static var sync: URL { directory("Sync") }
    public static var snapshot: URL { root.appending(path: "snapshot.json") }

    public static var defaults: UserDefaults { UserDefaults(suiteName: identifier) ?? .standard }
}
