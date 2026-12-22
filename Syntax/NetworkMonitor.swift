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

    /// Plusieurs parties de l'app (file de messages, session invité, future sync Notes/Rappels…)
    /// ont chacune besoin d'être prévenues du retour réseau : on garde une liste, pas un seul slot.
    private var reconnectHandlers: [() -> Void] = []

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let wasOffline = !self.isOnline
                self.isOnline = satisfied
                if wasOffline && satisfied {
                    for handler in self.reconnectHandlers { handler() }
                }
            }
        }
        monitor.start(queue: queue)
    }

    /// Enregistre un observateur appelé à chaque transition hors-ligne → en-ligne.
    /// N'écrase jamais les observateurs déjà enregistrés par d'autres parties de l'app.
    func onReconnect(_ handler: @escaping () -> Void) {
        reconnectHandlers.append(handler)
    }
}
