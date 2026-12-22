import Foundation

/// Cache local en lecture : la liste des chats et le contenu de chaque chat sont gardés sur l'iPhone.
/// L'app affiche ce cache tout de suite, puis le serveur le met à jour quand il répond.
enum LocalCache {
    struct ChatEntry: Codable {
        let id: String
        let title: String?
        let projectId: String?
        let locked: Bool
        let messages: [ServerMessage]
    }

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("SyntaxCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static var listURL: URL { folder.appendingPathComponent("conversations.json") }

    private static func chatURL(_ id: String) -> URL {
        // Seuls lettres, chiffres et tirets : l'identifiant ne peut pas sortir du dossier de cache.
        let safe = String(id.filter { $0.isLetter || $0.isNumber || $0 == "-" })
        return folder.appendingPathComponent("chat-\(safe).json")
    }

    static func conversations() -> [ServerConversation] {
        guard let data = try? Data(contentsOf: listURL),
              let list = try? JSONDecoder().decode([ServerConversation].self, from: data) else { return [] }
        return list
    }

    static func saveConversations(_ list: [ServerConversation]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: listURL, options: .atomic)
    }

    static func chat(_ id: String) -> ChatEntry? {
        guard let data = try? Data(contentsOf: chatURL(id)) else { return nil }
        return try? JSONDecoder().decode(ChatEntry.self, from: data)
    }

    static func saveChat(id: String, title: String?, projectId: String?, locked: Bool, messages: [ServerMessage]) {
        let entry = ChatEntry(id: id, title: title, projectId: projectId, locked: locked, messages: messages)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: chatURL(id), options: .atomic)
    }

    /// Supprime tout le cache (à la déconnexion, pour qu'un autre compte ne voie pas les anciens chats).
    static func clear() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}
