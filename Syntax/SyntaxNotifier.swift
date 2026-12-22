import Foundation
import UserNotifications

/// Notifications de Syntax : « l'IA a fini de répondre ». Touchée, elle ouvre la conversation.
@MainActor
final class SyntaxNotifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = SyntaxNotifier()

    /// Identifiant de la conversation à ouvrir (rempli quand l'utilisateur touche une notification).
    @Published var pendingConversationID: String?

    private override init() { super.init() }

    /// À appeler au lancement : branche le délégué et demande l'autorisation une seule fois.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notifyReplyReady(conversationID: String, title: String) {
        let content = UNMutableNotificationContent()
        content.title = "Syntax a répondu"
        content.body = title.isEmpty ? "Ta réponse est prête." : title
        content.sound = .default
        content.userInfo = ["conversationID": conversationID]
        let request = UNNotificationRequest(
            identifier: "reply-\(conversationID)-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    // Bannière aussi quand l'app est ouverte (rappels inclus).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    // Touche sur la notification : on mémorise la conversation à ouvrir.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.content.userInfo["conversationID"] as? String
        Task { @MainActor in
            if let id { SyntaxNotifier.shared.pendingConversationID = id }
            completionHandler()
        }
    }
}
