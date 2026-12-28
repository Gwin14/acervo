import Foundation
import Network
import Observation

@MainActor
@Observable
public final class NetworkStatus {
    public static let shared = NetworkStatus()
    public private(set) var isOnline = true
    @ObservationIgnored public var onReconnect: (@MainActor () -> Void)?
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in NetworkStatus.shared.update(online) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    private func update(_ online: Bool) {
        let wasOffline = !isOnline
        isOnline = online
        if online, wasOffline { onReconnect?() }
    }
}
