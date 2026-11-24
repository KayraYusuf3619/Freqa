import Foundation
import Network

enum ConnectionKind: Equatable {
    case wifi
    case cellular
    case offline
    case constrained
}

/// Real-time network monitor using Apple's NWPathMonitor.
/// Drives the No/Low Connection banner and Auto Data Saver on Cellular.
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.freqa.networkmonitor")

    private(set) var currentStatus: ConnectionKind = .wifi
    private(set) var isConnected: Bool = true
    private(set) var isCellular: Bool = false
    private(set) var isLowConnection: Bool = false

    static let statusChangedNotification = Notification.Name("FreqaNetworkStatusChanged")

    private init() {}

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let connected = (path.status == .satisfied)
            let cellular = path.usesInterfaceType(.cellular)
            let constrained = path.isConstrained

            let newStatus: ConnectionKind
            if !connected {
                newStatus = .offline
            } else if constrained {
                newStatus = .constrained
            } else if cellular {
                newStatus = .cellular
            } else {
                newStatus = .wifi
            }

            DispatchQueue.main.async {
                self.isConnected = connected
                self.isCellular = cellular
                self.isLowConnection = constrained
                self.currentStatus = newStatus

                // Auto Data Saver on Cellular
                if AudioSettingsManager.shared.autoDataSaverOnCellular {
                    AudioSettingsManager.shared.applyCellularAutoDataSaver(isCellular: cellular)
                }

                NotificationCenter.default.post(name: NetworkMonitor.statusChangedNotification, object: nil)
            }
        }
        monitor.start(queue: queue)
    }
}
