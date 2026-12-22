import UIKit

// Catégories de retours haptiques utilisées en interne par l'app. L'utilisateur
// ne choisit pas un "style" dans les réglages : il y a UN SEUL interrupteur
// (Réglages > Accessibilité > Vibrations et retours haptiques). Quand il est
// désactivé, AUCUNE vibration n'est déclenchée, quelle que soit la catégorie.
enum VibrationStyle: String, CaseIterable, Identifiable {
    case navigation, success, warning, error, importantAction

    var id: String { rawValue }

    var title: String {
        switch self {
        case .navigation: return "Navigation"
        case .success: return "Succès"
        case .warning: return "Avertissement"
        case .error: return "Erreur"
        case .importantAction: return "Action importante"
        }
    }
}

enum Haptics {
    static let enabledKey = "hapticsEnabled"

    static var isEnabled: Bool {
        // true par défaut (valeur enregistrée au lancement) ; false dès que l'interrupteur est désactivé.
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// Joue le retour haptique adapté à la catégorie, sauf si l'utilisateur a
    /// désactivé les vibrations dans les réglages — dans ce cas, rien ne se
    /// passe jamais, pour n'importe quelle catégorie.
    static func play(_ category: VibrationStyle) {
        guard isEnabled else { return }
        switch category {
        case .navigation:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .importantAction:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }
}
