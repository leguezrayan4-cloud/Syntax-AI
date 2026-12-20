import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct Quota: Decodable { let daily: Int; let used: Int; let left: Int }
struct MeInfo: Decodable { let kind: String; let username: String?; let tier: String; let label: String; let quota: Quota }
struct AuthUser: Decodable { let username: String; let tier: String }
struct AuthReply: Decodable { let token: String; let user: AuthUser }
struct OKReply: Decodable { let ok: Bool }
struct ActiveJobReply: Decodable { let jobId: String? }

struct ServerConversation: Decodable, Identifiable, Equatable {
    let id: String
    var title: String
    var pinned: Bool
    var locked: Bool
    var projectId: String?
    var updatedAt: String?
    /// Vrai si le chat appartient à un projet partagé où tu es lecteur.
    var readOnly: Bool = false
    var projectRole: String?

    enum CodingKeys: String, CodingKey { case id, title, pinned, locked, projectId, updatedAt, readOnly, projectRole }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (try? c.decode(String.self, forKey: .title)) ?? "Nouvelle conversation"
        pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
        locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
        projectId = try? c.decode(String.self, forKey: .projectId)
        updatedAt = try? c.decode(String.self, forKey: .updatedAt)
        readOnly = (try? c.decode(Bool.self, forKey: .readOnly)) ?? false
        projectRole = try? c.decode(String.self, forKey: .projectRole)
    }
}

struct ConversationList: Decodable { let conversations: [ServerConversation] }
/// Sous-ligne d'une activité enregistrée (ex : un site visité pendant une recherche web).
struct ServerActivitySub: Decodable { let label: String; let text: String }

/// Ligne d'activité enregistrée avec la réponse (étapes, réflexion, outils) : elle revient à la
/// réouverture d'une conversation. Décodage tolérant : un champ manquant ne casse jamais le chat.
struct ServerActivity: Decodable {
    let id: String
    let label: String
    let args: String
    let result: String
    let failed: Bool
    let ms: Int?
    let subs: [ServerActivitySub]

    enum CodingKeys: String, CodingKey { case id, label, args, result, failed, ms, subs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString.lowercased()
        label = (try? c.decode(String.self, forKey: .label)) ?? "Étape"
        args = (try? c.decode(String.self, forKey: .args)) ?? ""
        result = (try? c.decode(String.self, forKey: .result)) ?? ""
        failed = (try? c.decode(Bool.self, forKey: .failed)) ?? false
        ms = try? c.decode(Int.self, forKey: .ms)
        subs = (try? c.decode([ServerActivitySub].self, forKey: .subs)) ?? []
    }
}

struct ServerMessage: Decodable {
    let role: String
    let content: String
    let reasoning: String?
    let activities: [ServerActivity]

    enum CodingKeys: String, CodingKey { case role, content, reasoning, activities }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decode(String.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        reasoning = try? c.decode(String.self, forKey: .reasoning)
        activities = (try? c.decode([ServerActivity].self, forKey: .activities)) ?? []
    }
}

struct ServerConversationDetail: Decodable {
    let id: String
    let title: String?
    let messages: [ServerMessage]
    let locked: Bool
    let projectId: String?

    enum CodingKeys: String, CodingKey { case id, title, messages, locked, projectId }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try? c.decode(String.self, forKey: .title)
        messages = (try? c.decode([ServerMessage].self, forKey: .messages)) ?? []
        locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
        projectId = try? c.decode(String.self, forKey: .projectId)
    }
}

struct PatchReply: Decodable {
    let id: String
    let title: String?
    let pinned: Bool?
    let locked: Bool?
    let projectId: String?
}

struct ServerProject: Decodable, Identifiable, Equatable {
    let id: String
    var name: String
    let createdAt: String?
    let updatedAt: String?
    /// owner, editor ou reader (nil pour un ancien serveur : considéré comme propriétaire).
    var role: String?
    var shared: Bool?
    var ownerName: String?
}

struct ServerMember: Decodable, Identifiable, Equatable {
    let userId: String
    let username: String
    let role: String
    var id: String { userId }
}

struct MembersReply: Decodable { let members: [ServerMember] }

struct ProjectsReply: Decodable { let projects: [ServerProject] }
struct ProjectReply: Decodable { let project: ServerProject; let projects: [ServerProject]? }

struct MemoryNote: Decodable, Identifiable { let id: String; let text: String }
struct NotesReply: Decodable { let notes: [MemoryNote] }

enum API {
    /// Prépare une requête : clé de l'app, plus compte (jeton) ou invité (identifiant d'appareil).
    static func request(_ method: String, _ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 30, query: String? = nil) throws -> URLRequest {
        var url = Config.serverURL.appendingPathComponent(path)
        if let query, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.percentEncodedQuery = query
            url = comps.url ?? url
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(Config.apiKey, forHTTPHeaderField: "X-Syntax-Key")
        req.setValue("true", forHTTPHeaderField: "ngrok-skip-browser-warning")
        if let token = Session.token {
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        } else {
            req.setValue(Session.guestID, forHTTPHeaderField: "X-Syntax-Guest")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    static func send<T: Decodable>(_ type: T.Type, _ method: String, _ path: String, body: [String: Any]? = nil, query: String? = nil) async throws -> T {
        let req = try request(method, path, body: body, query: query)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError(message: errorMessage(data, code))
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func errorMessage(_ data: Data, _ code: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let e = obj["error"] as? String { return e }
        return "Erreur serveur (\(code))."
    }
}
