#if os(iOS)
import AcervoKit
import BackgroundTasks
import CloudKit
import UIKit

final class PhoneDelegate: NSObject, UIApplicationDelegate {
    nonisolated static let refreshID = "br.dev.fabiosantos.acervo.refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // CKSyncEngine listens for silent pushes once the app is registered.
        if CloudSync.isEntitled { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        c.delegateClass = SceneDelegate.self
        return c
    }

    static func scheduleRefresh() {
        let r = BGAppRefreshTaskRequest(identifier: refreshID)
        r.earliestBeginDate = .now.addingTimeInterval(45 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func refresh() async {
        scheduleRefresh()
        await AppModel.shared.library.refresh()
        if AppModel.shared.sync.mode == .automatic { await AppModel.shared.sync.syncNow() }
        AppModel.shared.library.writeSnapshot()
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let share = options.cloudKitShareMetadata { join(share) }
        if let shortcut = options.shortcutItem { run(shortcut) }
    }

    func windowScene(_ scene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) { join(metadata) }

    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool { run(item); return true }

    func sceneDidEnterBackground(_ scene: UIScene) { PhoneDelegate.scheduleRefresh() }

    private func run(_ item: UIApplicationShortcutItem) {
        switch item.type {
        case "paste": AppModel.shared.pasteIntoLibrary()
        case "note": AppModel.shared.router.sheet = .add(text: nil)
        default: AppModel.shared.router.sheet = .rediscover
        }
    }

    private func join(_ metadata: CKShare.Metadata) { AppModel.shared.join(metadata) }
}
#endif
