import Foundation
import Network

/// Surveille l'état réel de la connexion (Wi-Fi / cellulaire) via NWPathMonitor,
/// pour ne relancer la file d'attente hors-ligne QUE quand le réseau revient
/// vraiment — jamais sur un simple minuteur qui retenterait en boucle à l'aveugle.
@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isOnline = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "syntax.network-monitor")

    /// Appelé une seule fois, quand on repasse de hors-ligne à en-ligne.
    var onReconnect: (() -> Void)?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let wasOffline = !self.isOnline
                self.isOnline = satisfied
                if wasOffline && satisfied {
                    self.onReconnect?()
                }
            }
        }
        monitor.start(queue: queue)
    }
}
