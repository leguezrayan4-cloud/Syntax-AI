import UIKit
import SwiftUI
import Foundation
import Combine
import PhotosUI

struct Message: Identifiable {
    let id = UUID()
    let role: String            // "user" ou "assistant"
    var text: String
    var reasoning: String = ""
    var activities: [Activity] = []
    var queued = false          // message en attente réseau (uniquement si l'appareil est vraiment hors ligne)
    var cancelled = false       // vrai si l'utilisateur a arrêté la génération en cours
    /// Images envoyées au modèle telles quelles (identifiants côté serveur) ; `imageData` = octets JPEG avant l'envoi.
    var imageIDs: [String] = []
    var imageData: [Data] = []
}

/// Sous-étape d'une activité (ex. « site visité : … »), révélée au dépliage.
struct ActivitySubline: Identifiable, Equatable {
    let id: String
    var icon: String
    var label: String
    var detail: String = ""
}

/// Nature d'une ligne d'activité : outil ou réflexion.
enum ActivityKind: Equatable {
    case tool
    case reasoning
}

/// Une étape d'activité d'une réponse, affichée façon terminal sous le message
/// (réflexion, outils…). La ligne est cliquable : elle déplie les sous-étapes,
/// les paramètres de l'outil et son résultat — ou le texte de la réflexion.
struct Activity: Identifiable, Equatable {
    let id: String
    var label: String
    var kind: ActivityKind = .tool
    var icon: String = "tool"
    var args: String = ""
    var result: String = ""
    var text: String = ""       // texte de la réflexion (kind == .reasoning)
    var running = true
    var failed = false
    var expanded = false
    var sublines: [ActivitySubline] = []
}

struct Outgoing {
    let bubbleID: UUID
    let text: String
}

/// Filtre défensif côté app : si un contenu contient encore des balises de réflexion,
/// elles sont dirigées vers la réflexion et jamais affichées dans la réponse.
/// Gère aussi la réflexion sans balise d'ouverture (le modèle n'écrit que la fermeture).
private struct ThinkingTagFilter {
    private static let openTags: [[Character]] = [
        Array("\u{3C}think\u{3E}"),
        Array("\u{3C}thinking\u{3E}"),
    ]
    private static let closeTags: [[Character]] = [
        Array("\u{3C}/think\u{3E}"),
        Array("\u{3C}/thinking\u{3E}"),
    ]

    private var inThink = false
    /// Vrai dès qu'une structure de réflexion a été vue : une fermeture seule ferme
    /// une réflexion implicite, mais ne doit pas reclasser la réponse ensuite.
    private var sawOpen = false
    private var pending: [Character] = []
    /// Texte provisoire déjà placé dans la réponse tant qu'aucune structure n'est vue :
    /// si une fermeture seule arrive, tout ce préfixe était en fait de la réflexion.
    private var provisional = ""

    mutating func feed(_ chunk: String, reasoning: inout String, answer: inout String) {
        pending.append(contentsOf: chunk)
        while true {
            if inThink {
                if let hit = firstIndex(of: Self.closeTags) {
                    reasoning += String(pending[..<hit.index])
                    pending.removeFirst(hit.index + hit.length)
                    inThink = false
                    sawOpen = true
                    continue
                }
                let keep = partialSuffixLength(of: Self.closeTags)
                let emitCount = pending.count - keep
                if emitCount > 0 {
                    reasoning += String(pending.prefix(emitCount))
                    pending.removeFirst(emitCount)
                }
                break
            }

            let open = firstIndex(of: Self.openTags)
            let close = firstIndex(of: Self.closeTags)
            // Réflexion sans balise d'ouverture : tout ce qui précède la fermeture
            // (y compris ce qui avait commencé à streamer comme réponse) est de la réflexion.
            if let closeHit = close, !sawOpen, (open == nil || closeHit.index < open!.index) {
                let before = String(pending[..<closeHit.index])
                let moved = provisional + before
                if !provisional.isEmpty, answer.hasSuffix(provisional) {
                    answer.removeLast(provisional.count)
                }
                provisional = ""
                reasoning += moved
                pending.removeFirst(closeHit.index + closeHit.length)
                sawOpen = true
                continue
            }
            if let openHit = open {
                answer += String(pending[..<openHit.index])
                provisional = ""
                pending.removeFirst(openHit.index + openHit.length)
                sawOpen = true
                inThink = true
                continue
            }
            let keep = partialSuffixLength(of: Self.openTags + Self.closeTags)
            let emitCount = pending.count - keep
            if emitCount > 0 {
                let chunkText = String(pending.prefix(emitCount))
                answer += chunkText
                if !sawOpen { provisional += chunkText }
                pending.removeFirst(emitCount)
            }
            break
        }
    }

    mutating func flush(reasoning: inout String, answer: inout String) {
        defer { pending = []; provisional = "" }
        guard !pending.isEmpty else { return }
        let rest = String(pending)
        if inThink { reasoning += rest } else { answer += rest }
    }

    /// Après un reclassement serveur (texte déplacé de la réponse vers la réflexion),
    /// le tampon partiel appartenait au texte déplacé : on repart proprement en réponse.
    mutating func realign() {
        pending = []
        provisional = ""
        inThink = false
        sawOpen = true
    }

    /// Première balise trouvée parmi `tags`, insensible à la casse.
    private func firstIndex(of tags: [[Character]]) -> (index: Int, length: Int)? {
        guard !pending.isEmpty else { return nil }
        for start in 0..<pending.count {
            for tag in tags where matches(tag, at: start) {
                return (start, tag.count)
            }
        }
        return nil
    }

    /// Longueur du suffixe de `pending` qui peut être le début d'une des balises.
    private func partialSuffixLength(of tags: [[Character]]) -> Int {
        guard !pending.isEmpty else { return 0 }
        let maxLen = min(20, pending.count)
        guard maxLen > 0 else { return 0 }
        for len in stride(from: maxLen, through: 1, by: -1) {
            let start = pending.count - len
            for tag in tags where len <= tag.count && matches(Array(tag.prefix(len)), at: start) {
                return len
            }
        }
        return 0
    }

    private func matches(_ tag: [Character], at start: Int) -> Bool {
        guard start >= 0, start + tag.count <= pending.count else { return false }
        for offset in 0..<tag.count {
            let expected = String(tag[offset])
            let actual = String(pending[start + offset]).lowercased()
            if actual != expected { return false }
        }
        return true
    }
}

/// Découpe défensive d'un texte déjà enregistré : les balises de réflexion ne doivent
/// jamais réapparaître dans le corps de la réponse après un rechargement.
enum ThinkingText {
    static func split(_ text: String) -> (answer: String, reasoning: String) {
        let pattern = "(?is)\u{3C}think(?:ing)?\u{3E}(.*?)(?:\u{3C}/think(?:ing)?\u{3E}|$)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (text, "")
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if !matches.isEmpty {
            var reasoning = ""
            let answer = NSMutableString(string: text)
            for match in matches.reversed() {
                if match.numberOfRanges > 1 {
                    reasoning = ns.substring(with: match.range(at: 1)) + reasoning
                }
                answer.replaceCharacters(in: match.range, with: "")
            }
            return (answer.trimmingCharacters(in: .whitespacesAndNewlines),
                    reasoning.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // Ancienne réponse enregistrée avec une réflexion sans balise d'ouverture :
        // le texte avant la fermeture est de la réflexion.
        let closePattern = "(?is)^(.*?)(?:\u{3C}/think(?:ing)?\u{3E})"
        if let closeRegex = try? NSRegularExpression(pattern: closePattern),
           let match = closeRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
           match.numberOfRanges > 1 {
            let reasoning = ns.substring(with: match.range(at: 1))
            let answer = ns.substring(from: match.range.location + match.range.length)
            return (answer.trimmingCharacters(in: .whitespacesAndNewlines),
                    reasoning.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return (text, "")
    }
}

/// Session indépendante d'une conversation : chaque chat possède son propre état,
/// sa file d'attente et sa génération en cours. Une génération continue même quand
/// l'utilisateur affiche un autre chat ou en crée un nouveau.
@MainActor
final class ChatSession: ObservableObject {
    /// Clé interne stable (clé brouillon ou identifiant serveur au moment de la création).
    let key: String
    @Published var serverID: String?
    @Published var messages: [Message] = []
    @Published var isWriting = false
    @Published var queue: [Outgoing] = []
    @Published var streamingID: UUID?
    @Published var errorText: String?
    @Published var title: String?
    @Published var projectID: String?

    var loaded = false
    var draining = false
    var stopRequested = false
    var activeTask: URLSessionTask?
    var activeJobID: String?
    var drainTask: Task<Void, Never>?

    init(key: String = UUID().uuidString.lowercased(), serverID: String? = nil) {
        self.key = key
        self.serverID = serverID
    }

    var identity: String { serverID ?? key }
    var isDraft: Bool { serverID == nil }
}

@MainActor
final class ChatViewModel: ObservableObject {
    /// Saisie partagée par l'écran (vidée à l'envoi / au changement de chat).
    @Published var input = ""
    @Published var pendingFiles: [PendingFile] = []
    /// Nombre d'images / vidéos en cours d'analyse (affiche un indicateur dans la barre de saisie).
    @Published var mediaLoading = 0
    @Published var conversations: [ServerConversation] = []
    @Published var projects: [ServerProject] = []
    /// Suggestions de démarrage (liées à l'actualité, fournies par le serveur ; sinon liste fixe).
    @Published var starters: [String] = Starters.all
    /// Palier choisi dans la barre de saisie (Free/Trust/Pro) : envoyé avec chaque message,
    /// indépendamment du compte. Persiste d'une conversation (et d'un lancement) à l'autre.
    @Published var replyTier: ReplyTier = .pro {
        didSet { UserDefaults.standard.set(replyTier.rawValue, forKey: AppSettings.replyTierKey) }
    }

    /// Session affichée à l'écran. Les autres sessions vivent dans `sessions`
    /// et continuent leur génération en arrière-plan.
    @Published private(set) var currentSession: ChatSession

    private var sessions: [String: ChatSession] = [:]
    private var sessionObservers: [ObjectIdentifier: AnyCancellable] = [:]
    /// Jeton de navigation : évite qu'un chargement réseau lent n'écrase un choix plus récent.
    private var navigationToken = UUID()
    private static let lastChatKey = "lastChatID"
    private var restoredOnLaunch = false
    private let networkCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .dnsLookupFailed, .cannotFindHost, .cannotConnectToHost,
        .dataNotAllowed, .internationalRoamingOff,
    ]

    init() {
        let draft = ChatSession()
        currentSession = draft
        sessions[draft.key] = draft
        observeSession(draft)
        if let raw = UserDefaults.standard.string(forKey: AppSettings.replyTierKey),
           let saved = ReplyTier(rawValue: raw) {
            replyTier = saved
        }
        // Cache local : la liste s'affiche tout de suite, avant la réponse du serveur.
        conversations = LocalCache.conversations()
    }

    // MARK: - Progression vers l'interface (session courante)

    var currentSessionIdentity: String { currentSession.identity }
    /// Identité de l'instance de session affichée (change uniquement quand on change de chat).
    var currentSessionToken: ObjectIdentifier { ObjectIdentifier(currentSession) }
    var messages: [Message] { currentSession.messages }
    var isWriting: Bool { currentSession.isWriting }
    var queue: [Outgoing] { currentSession.queue }
    var streamingID: UUID? { currentSession.streamingID }
    var errorText: String? {
        get { currentSession.errorText }
        set { currentSession.errorText = newValue }
    }
    var currentID: String? { currentSession.serverID }
    var currentTitle: String? { currentSession.title }
    var activeProjectID: String? {
        get { currentSession.projectID }
        set { currentSession.projectID = newValue }
    }

    var currentConversation: ServerConversation? {
        guard let id = currentID else { return nil }
        return conversations.first { $0.id == id }
    }

    var displayTitle: String {
        if let currentConversation, !currentConversation.title.isEmpty { return currentConversation.title }
        if let currentTitle, !currentTitle.isEmpty { return currentTitle }
        return "Nouvelle conversation"
    }

    var currentIsPinned: Bool { currentConversation?.pinned ?? false }
    var currentIsLocked: Bool { currentConversation?.locked ?? false }

    /// Lecture seule : chat d'un projet partagé où tu es lecteur (ou projet choisi en lecture seule).
    var currentIsReadOnly: Bool {
        if let c = currentConversation { return c.readOnly }
        if let pid = currentProjectID, projects.first(where: { $0.id == pid })?.role == "reader" { return true }
        return false
    }
    var canManageCurrent: Bool { currentID != nil && !messages.isEmpty }

    var currentProjectID: String? {
        if let currentConversation { return currentConversation.projectId }
        return activeProjectID
    }

    func projectName(_ id: String?) -> String? {
        guard let id else { return nil }
        return projects.first { $0.id == id }?.name
    }

    func conversationCount(in project: ServerProject) -> Int {
        conversations.filter { $0.projectId == project.id }.count
    }

    /// Vrai si une génération tourne dans cette conversation (même si elle n'est pas affichée).
    func isWriting(in conversationID: String) -> Bool {
        sessions[conversationID]?.isWriting ?? false
    }

    func hasPendingQueue(in conversationID: String) -> Bool {
        !(sessions[conversationID]?.queue.isEmpty ?? true)
    }

    // MARK: - Observation des sessions

    private func observeSession(_ session: ChatSession) {
        let oid = ObjectIdentifier(session)
        guard sessionObservers[oid] == nil else { return }
        sessionObservers[oid] = session.objectWillChange.sink { [weak self] _ in
            // Toutes les mutations de session ont lieu sur le main actor : on rediffuse
            // la notification pour que les vues qui observent le view model se mettent à jour.
            if #available(iOS 17.0, *) {
                MainActor.assumeIsolated {
                    self?.objectWillChange.send()
                }
            } else {
                Task { @MainActor in
                    self?.objectWillChange.send()
                }
            }
        }
    }

    private func registerSession(_ session: ChatSession) {
        sessions[session.serverID ?? session.key] = session
        observeSession(session)
    }

    private func setCurrentSession(_ session: ChatSession) {
        observeSession(session)
        if currentSession !== session {
            currentSession = session
        }
        rememberCurrentIfNeeded()
    }

    private func rememberCurrentIfNeeded() {
        if let id = currentSession.serverID {
            UserDefaults.standard.set(id, forKey: Self.lastChatKey)
        }
    }

    private func forgetLastConversation(_ id: String) {
        if UserDefaults.standard.string(forKey: Self.lastChatKey) == id {
            UserDefaults.standard.removeObject(forKey: Self.lastChatKey)
        }
    }

    /// Un identifiant serveur vient d'être attribué à une session (nouveau chat créé ou
    /// réponse automatique). On la range sous cet identifiant sans interrompre son flux.
    private func adopt(serverID: String, for session: ChatSession) {
        let previousLookup = session.serverID ?? session.key
        session.serverID = serverID
        if previousLookup != serverID {
            sessions.removeValue(forKey: previousLookup)
        }
        sessions[serverID] = session
        if currentSession === session {
            rememberCurrentIfNeeded()
        }
    }

    // MARK: - Chargement (silencieux pour l'actualisation en arrière-plan)

    func refreshAll(silent: Bool = true) async {
        await loadList(silent: silent)
        await loadProjects(silent: silent)
        await loadStarters()
    }

    func loadStarters() async {
        if let r = try? await API.send(StartersReply.self, "GET", "api/starters"), !r.starters.isEmpty {
            if starters != r.starters { starters = r.starters }
        }
    }

    func loadList(silent: Bool = false) async {
        do {
            let r = try await API.send(ConversationList.self, "GET", "api/conversations")
            if conversations != r.conversations { conversations = r.conversations }
            LocalCache.saveConversations(conversations)
            // Synchronise titre / projet des sessions connues sans écraser une génération en cours.
            for session in sessions.values {
                guard let id = session.serverID,
                      let c = conversations.first(where: { $0.id == id }) else { continue }
                if !session.isWriting {
                    if session.title != c.title { session.title = c.title }
                    if session.projectID != c.projectId { session.projectID = c.projectId }
                }
            }
        } catch {
            if !silent { currentSession.errorText = error.localizedDescription }
        }
    }

    func loadProjects(silent: Bool = false) async {
        do {
            let r = try await API.send(ProjectsReply.self, "GET", "api/projects")
            if projects != r.projects { projects = r.projects }
        } catch {
            if !silent { currentSession.errorText = error.localizedDescription }
        }
    }

    // MARK: - Conversations

    /// Ouvre une nouvelle section de chat (brouillon). Elle n'est enregistrée côté serveur
    /// qu'au premier message envoyé. Autorisé même pendant une génération dans un autre chat.
    func newChat(projectID: String? = nil) {
        navigationToken = UUID()
        let cur = currentSession
        if cur.serverID == nil && cur.messages.isEmpty && cur.queue.isEmpty && !cur.isWriting && !cur.draining {
            cur.projectID = projectID
            cur.errorText = nil
            return
        }
        let draft = ChatSession()
        draft.projectID = projectID
        registerSession(draft)
        setCurrentSession(draft)
    }

    /// Ouvre une conversation. Si elle a déjà une session en mémoire, on y revient
    /// immédiatement (la génération en cours continue) sans recharger depuis le serveur.
    func open(_ c: ServerConversation) async {
        navigationToken = UUID()
        let token = navigationToken
        if let existing = sessions[c.id] {
            guard navigationToken == token else { return }
            setCurrentSession(existing)
            if !existing.isWriting && !existing.draining {
                if !existing.queue.isEmpty && !existing.stopRequested { startDrain(existing) }
                await resumeIfRunning(for: existing)
            }
            return
        }
        // Cache local : si ce chat a déjà été lu, on l'affiche tout de suite, puis le serveur le met à jour.
        var cachedShown = false
        if let cached = LocalCache.chat(c.id) {
            let cachedSession = ChatSession(key: c.id, serverID: c.id)
            cachedSession.title = cached.title ?? c.title
            cachedSession.projectID = cached.projectId ?? c.projectId
            cachedSession.messages = Self.loadedMessages(cached.messages)
            cachedSession.loaded = true
            registerSession(cachedSession)
            setCurrentSession(cachedSession)
            cachedShown = true
        }
        do {
            let d = try await API.send(ServerConversationDetail.self, "GET", "api/conversations/\(c.id)")
            // Un autre chat a été ouvert (ou un brouillon créé) pendant l'attente réseau.
            guard navigationToken == token else { return }
            // Une session a pu être créée pendant l'attente réseau (ack d'un envoi).
            if let existing = sessions[c.id] {
                if cachedShown, !existing.isWriting, !existing.draining {
                    existing.title = d.title ?? c.title
                    existing.projectID = d.projectId ?? c.projectId
                    existing.messages = Self.loadedMessages(d.messages)
                }
                LocalCache.saveChat(id: c.id, title: d.title ?? c.title, projectId: d.projectId ?? c.projectId, locked: d.locked, messages: d.messages)
                setCurrentSession(existing)
                await resumeIfRunning(for: existing)
                return
            }
            let session = ChatSession(key: c.id, serverID: c.id)
            session.title = d.title ?? c.title
            session.projectID = d.projectId ?? c.projectId
            session.messages = Self.loadedMessages(d.messages)
            session.loaded = true
            LocalCache.saveChat(id: c.id, title: session.title, projectId: session.projectID, locked: d.locked, messages: d.messages)
            registerSession(session)
            setCurrentSession(session)
            await resumeIfRunning(for: session)
        } catch {
            // Hors ligne : la version du cache reste affichée, sans erreur bloquante.
            if !cachedShown {
                currentSession.errorText = error.localizedDescription
                Haptics.play(.error)
            }
        }
    }

    /// Convertit les messages du serveur (ou du cache local) en messages affichés.
    static func loadedMessages(_ items: [ServerMessage]) -> [Message] {
        items.map { m in
            if m.role == "assistant" {
                let split = ThinkingText.split(m.content)
                let stored = m.reasoning ?? ""
                let reasoning = [stored, split.reasoning]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n\n")
                var loaded = Message(role: m.role, text: split.answer, reasoning: reasoning)
                if !reasoning.isEmpty {
                    loaded.activities = [Self.archivedReasoningActivity(reasoning)]
                }
                return loaded
            }
            var loadedUser = Message(role: m.role, text: m.content)
            loadedUser.imageIDs = m.images ?? []
            return loadedUser
        }
    }

    func rename(_ c: ServerConversation, to title: String) async {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["title": clean])
            let newTitle = r.title ?? clean
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].title = newTitle
            }
            if let session = sessions[c.id] {
                session.title = newTitle
            }
            ToastCenter.shared.show(.success, "Conversation renommée")
            Haptics.play(.success)
        } catch {
            currentSession.errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func renameCurrent(to title: String) async {
        guard let c = currentConversation else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await rename(c, to: title)
    }

    func togglePin(_ c: ServerConversation) async {
        let wanted = !c.pinned
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["pinned": wanted])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].pinned = r.pinned ?? wanted
            }
            Haptics.play(.navigation)
            ToastCenter.shared.show(.success, wanted ? "Conversation épinglée" : "Conversation désépinglée")
        } catch {
            currentSession.errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func togglePinCurrent() async {
        guard let c = currentConversation else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await togglePin(c)
    }

    func setLocked(_ c: ServerConversation, locked: Bool) async {
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["locked": locked])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].locked = r.locked ?? locked
            }
            Haptics.play(.success)
            ToastCenter.shared.show(.success, locked ? "Conversation verrouillée" : "Conversation déverrouillée")
        } catch {
            currentSession.errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func setCurrentLocked(_ locked: Bool) async {
        guard let id = currentID else { return }
        if currentConversation == nil { await loadList(silent: true) }
        guard let c = conversations.first(where: { $0.id == id }) else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await setLocked(c, locked: locked)
    }

    func toggleLockCurrent() async {
        let locked = currentIsLocked
        if locked {
            // Enlever un verrou demande Face ID.
            guard await ChatLock.authenticate() else { return }
            await setCurrentLocked(false)
        } else {
            await setCurrentLocked(true)
        }
    }

    /// Retire une session de la mémoire et coupe sa génération locale. Si c'était la session
    /// affichée, on bascule immédiatement sur un nouveau brouillon.
    private func discardSession(_ session: ChatSession) {
        session.stopRequested = true
        session.activeTask?.cancel()
        session.drainTask?.cancel()
        session.drainTask = nil
        session.isWriting = false
        session.streamingID = nil
        session.draining = false
        sessions.removeValue(forKey: session.serverID ?? session.key)
        sessionObservers.removeValue(forKey: ObjectIdentifier(session))
        if currentSession === session {
            let draft = ChatSession()
            registerSession(draft)
            setCurrentSession(draft)
        }
    }

    func delete(_ c: ServerConversation) async {
        if let session = sessions[c.id], !session.queue.isEmpty {
            session.errorText = "Impossible de supprimer ce chat : un message est en attente."
            if currentSession !== session { currentSession.errorText = session.errorText }
            Haptics.play(.error)
            return
        }
        if let session = sessions[c.id] {
            discardSession(session)
        }
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/conversations/\(c.id)")
            conversations.removeAll { $0.id == c.id }
            forgetLastConversation(c.id)
            ToastCenter.shared.show(.success, "Conversation supprimée")
            Haptics.play(.success)
        } catch {
            currentSession.errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func deleteCurrent() async {
        guard let id = currentID else { return }
        if let session = sessions[id], !session.queue.isEmpty {
            session.errorText = "Impossible de supprimer ce chat : un message est en attente."
            Haptics.play(.error)
            return
        }
        if let session = sessions[id] {
            discardSession(session)
        }
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/conversations/\(id)")
            conversations.removeAll { $0.id == id }
            forgetLastConversation(id)
            ToastCenter.shared.show(.success, "Conversation supprimée")
            Haptics.play(.success)
        } catch {
            currentSession.errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func exportText() -> String {
        messages.filter { !$0.text.isEmpty }
            .map { ($0.role == "user" ? "Toi : " : "Syntax : ") + $0.text }
            .joined(separator: "\n\n")
    }

    // MARK: - Projets

    @discardableResult
    func createProject(name: String) async -> ServerProject? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        do {
            let r = try await API.send(ProjectReply.self, "POST", "api/projects", body: ["name": clean])
            if let list = r.projects {
                projects = list
            } else {
                projects.removeAll { $0.id == r.project.id }
                projects.insert(r.project, at: 0)
            }
            ToastCenter.shared.show(.success, "Projet créé")
            Haptics.play(.success)
            return r.project
        } catch {
            currentSession.errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
            return nil
        }
    }

    func createProjectAndAddCurrent(name: String) async {
        if let project = await createProject(name: name) {
            await setCurrentProject(project.id)
        }
    }

    func renameProject(_ project: ServerProject, to name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let r = try await API.send(ProjectReply.self, "PATCH", "api/projects/\(project.id)", body: ["name": clean])
            if let list = r.projects {
                projects = list
            } else if let i = projects.firstIndex(where: { $0.id == project.id }) {
                projects[i].name = r.project.name
            }
            ToastCenter.shared.show(.success, "Projet renommé")
            Haptics.play(.success)
        } catch {
            currentSession.errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await loadProjects(silent: true)
    }

    /// Supprime un projet : le serveur le déplace dans la corbeille (30 jours) et
    /// remet ses conversations dans la liste principale.
    func deleteProject(_ project: ServerProject) async {
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/projects/\(project.id)")
            for session in sessions.values where session.projectID == project.id {
                session.projectID = nil
            }
            ToastCenter.shared.show(.success, "Projet placé dans la corbeille")
            Haptics.play(.success)
        } catch {
            currentSession.errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await refreshAll(silent: true)
    }

    /// Place une conversation dans un projet (ou l'en retire si `project` est nil).
    func moveConversation(_ c: ServerConversation, to project: ServerProject?) async {
        do {
            let projectValue: Any
            if let projectID = project?.id {
                projectValue = projectID
            } else {
                projectValue = NSNull()
            }
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)",
                                       body: ["projectId": projectValue])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].projectId = r.projectId
            }
            if let session = sessions[c.id] {
                session.projectID = r.projectId
            }
            Haptics.play(.success)
            if let project {
                ToastCenter.shared.show(.success, "Ajoutée au projet « \(project.name) »")
            } else {
                ToastCenter.shared.show(.info, "Retirée du projet")
            }
        } catch {
            currentSession.errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await loadList(silent: true)
        await loadProjects(silent: true)
    }

    /// Attribue le chat courant à un projet. Si la conversation est déjà enregistrée, on la déplace ;
    /// sinon le projet sera envoyé avec le prochain message.
    func setCurrentProject(_ projectID: String?) async {
        if let c = currentConversation {
            let project = projects.first { $0.id == projectID }
            await moveConversation(c, to: project)
        } else {
            activeProjectID = projectID
            if let projectID, let p = projects.first(where: { $0.id == projectID }) {
                ToastCenter.shared.show(.success, "Ce chat sera ajouté au projet « \(p.name) »")
            } else if projectID == nil {
                ToastCenter.shared.show(.info, "Retiré du projet")
            }
            Haptics.play(.navigation)
        }
    }

    // MARK: - Envoi avec file d'attente (par session)

    /// Ajoute des fichiers à joindre au prochain message (les textes sont lus tout de suite).
    func addFiles(_ urls: [URL]) {
        var failed = 0
        for url in urls {
            guard pendingFiles.count < Attachments.maxFiles else { failed += 1; continue }
            if let f = Attachments.read(url) { pendingFiles.append(f) } else { failed += 1 }
        }
        if failed > 0 {
            ToastCenter.shared.show(.error, "\(failed) fichier(s) ignoré(s) : seuls les textes, le code et les PDF sont acceptés ici (les images et vidéos passent par « + ») (max \(Attachments.maxFiles)).")
        }
    }

    /// Ajoute des images / vidéos choisies dans la photothèque : analysées sur l'appareil, puis jointes.
    func addMedia(_ items: [PhotosPickerItem]) async {
        var failed = 0
        for item in items {
            guard pendingFiles.count + mediaLoading < Attachments.maxFiles else { failed += 1; continue }
            mediaLoading += 1
            let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            let base = nextMediaName(isVideo ? "Vidéo" : "Image")
            let file = await Attachments.readMedia(item, name: base)
            mediaLoading -= 1
            if let file { pendingFiles.append(file) } else { failed += 1 }
        }
        if failed > 0 {
            ToastCenter.shared.show(.error, "\(failed) image(s) ou vidéo(s) ignorée(s) (illisible ou max \(Attachments.maxFiles) pièces jointes).")
        }
    }

    /// « Image 1 », « Image 2 »… : premier numéro libre parmi les pièces jointes en attente.
    private func nextMediaName(_ prefix: String) -> String {
        var n = 1
        while pendingFiles.contains(where: { $0.name.hasPrefix("\(prefix) \(n).") }) { n += 1 }
        return "\(prefix) \(n)"
    }

    func removeFile(_ id: UUID) {
        if let url = pendingFiles.first(where: { $0.id == id })?.videoURL { try? FileManager.default.removeItem(at: url) }
        pendingFiles.removeAll { $0.id == id }
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingFiles.isEmpty, !currentIsReadOnly else { return }
        // Les images partent telles quelles au modèle (pas de résumé) ; seuls les textes sont écrits dans le message.
        let imageData = pendingFiles.filter { $0.kind == .image }.compactMap { $0.image?.jpegData(compressionQuality: 0.85) }
        let textFiles = pendingFiles.filter { $0.kind != .image }
        let body = (text.isEmpty && textFiles.isEmpty && !imageData.isEmpty)
            ? (imageData.count > 1 ? "Voici des images." : "Voici une image.") : text
        let full = Attachments.compose(text: body, files: textFiles)
        for url in pendingFiles.compactMap(\.videoURL) { try? FileManager.default.removeItem(at: url) }
        pendingFiles = []
        let session = currentSession
        session.stopRequested = false
        input = ""
        session.errorText = nil
        var bubble = Message(role: "user", text: full, queued: true)
        bubble.imageData = imageData
        session.messages.append(bubble)
        session.queue.append(Outgoing(bubbleID: bubble.id, text: full))
        startDrain(session)
    }

    /// Démarre (ou relance) la file d'attente d'une session dans sa propre tâche.
    private func startDrain(_ session: ChatSession) {
        guard !session.draining, session.drainTask == nil, !session.stopRequested else { return }
        session.isWriting = true
        session.drainTask = Task { @MainActor [weak self, weak session] in
            guard let self, let session else { return }
            let stoppedOffline = await self.drainLoop(session, force: false)
            session.drainTask = nil
            // Un message a pu arriver juste après la fin de la boucle. On ne relance PAS
            // automatiquement si on vient de s'arrêter faute de réseau : sinon on retente
            // instantanément en boucle, sans délai, tant que l'appareil est hors ligne
            // (c'est ce qui causait le clignotement « en attente d'envoi » à l'infini).
            // Le retour réseau relance via NetworkMonitor.onReconnect → resumePendingQueues().
            if !stoppedOffline && !session.queue.isEmpty && !session.stopRequested && !session.draining {
                self.startDrain(session)
            }
        }
    }

    /// Relance les files d'attente en attente (retour du réseau / de l'app au premier plan).
    /// Ne relance pas une session que l'utilisateur a arrêtée volontairement.
    func resumePendingQueues() {
        for session in sessions.values
        where !session.queue.isEmpty && !session.isWriting && !session.draining && !session.stopRequested && session.drainTask == nil {
            startDrain(session)
        }
    }

    /// Bouton « Réessayer » de la barre de file d'attente (session courante).
    func drain(force: Bool = false) async {
        if force { currentSession.stopRequested = false }
        await drainLoop(currentSession, force: force)
    }

    /// Envoie les messages en attente, dans l'ordre. S'arrête si l'appareil est hors ligne.
    /// Retourne `true` si l'envoi s'est arrêté faute de réseau (pour empêcher tout appelant
    /// de relancer aussitôt la file en boucle serrée tant que la connexion n'est pas revenue).
    @discardableResult
    private func drainLoop(_ session: ChatSession, force: Bool) async -> Bool {
        if force { session.stopRequested = false }
        guard !session.draining, force || !session.stopRequested else { return false }
        session.draining = true
        var stoppedOffline = false
        while !session.queue.isEmpty && !session.stopRequested {
            let next = session.queue.removeFirst()
            session.isWriting = true
            let ok = await stream(next, session: session)
            if ok, let conversationID = session.serverID {
                let inBackground = await MainActor.run { UIApplication.shared.applicationState != .active }
                if inBackground {
                    let title = session.title ?? ""
                    await MainActor.run { SyntaxNotifier.shared.notifyReplyReady(conversationID: conversationID, title: title) }
                }
            }
            if session.stopRequested { break }
            if !ok {
                stoppedOffline = true
                if session.messages.contains(where: { $0.id == next.bubbleID }),
                   !session.queue.contains(where: { $0.bubbleID == next.bubbleID }) {
                    session.queue.insert(next, at: 0)
                }
                // Tous les messages restants sont réellement en attente (même style pointillé).
                for pending in session.queue {
                    if let ui = session.messages.firstIndex(where: { $0.id == pending.bubbleID }) {
                        session.messages[ui].queued = true
                    }
                }
                break
            }
        }
        session.isWriting = false
        session.draining = false
        await loadList(silent: true)
        // Un message a pu être mis en file pendant le rechargement de la liste.
        // En cas d'arrêt hors ligne ou d'arrêt demandé, on attend le prochain envoi / réveil.
        if !stoppedOffline && !session.stopRequested && !session.queue.isEmpty && !session.draining {
            return await drainLoop(session, force: true)
        }
        return stoppedOffline
    }

    /// Arrête la génération en cours de la conversation affichée. Le texte déjà reçu est conservé.
    func stopGeneration() {
        stopGeneration(currentSession)
    }

    func stopGeneration(_ session: ChatSession) {
        guard session.isWriting || session.draining || session.activeTask != nil || session.activeJobID != nil else { return }
        session.stopRequested = true
        session.activeTask?.cancel()
        // Conserve toutes les lignes d'activité et le texte déjà reçu ; marque la bulle comme annulée.
        if let idx = session.messages.lastIndex(where: { $0.role == "assistant" }) {
            session.messages[idx].cancelled = true
            for j in session.messages[idx].activities.indices where session.messages[idx].activities[j].running {
                session.messages[idx].activities[j].running = false
            }
        }
        // Le serveur conserve le texte partiel et annule la génération du job.
        if let jid = session.activeJobID {
            Task { _ = try? await API.send(OKReply.self, "POST", "api/jobs/\(jid)/cancel") }
        }
    }

    /// Attend que la session courante redevienne inactive (après un arrêt demandé).
    private func waitUntilIdle(_ session: ChatSession, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while (session.isWriting || session.draining) && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// Attend que le serveur ait soldé la génération annulée d'une conversation
    /// (sinon un nouvel envoi immédiat reçoit « Une réponse est déjà en cours »).
    private func waitUntilServerIdle(_ session: ChatSession, attempts: Int = 25) async {
        guard let cid = session.serverID else { return }
        for _ in 0..<attempts {
            let active = try? await API.send(ActiveJobReply.self, "GET", "api/jobs/active",
                                             query: "conversationId=\(cid)")
            if active?.jobId == nil { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Déroule ou replie une ligne d'activité (réflexion, outil) d'un message de la session courante.
    func toggleActivity(_ messageID: UUID, activityID: String) {
        let session = currentSession
        guard let i = session.messages.firstIndex(where: { $0.id == messageID }),
              let j = session.messages[i].activities.firstIndex(where: { $0.id == activityID }) else { return }
        session.messages[i].activities[j].expanded.toggle()
    }

    /// Ligne d'activité archivée pour une réflexion relue depuis le serveur.
    private static func archivedReasoningActivity(_ text: String) -> Activity {
        Activity(id: "reflexion-archivee", label: "Réflexion", kind: .reasoning, icon: "reflection",
                 text: text, running: false)
    }

    /// Bulle assistant avec la ligne « Réflexion » déjà en attente : elle tourne tant que
    /// le modèle travaille et disparaît d'elle-même si la réponse arrive sans réflexion.
    private static let reasoningLabels = [
        "Analyse de la demande",
        "Réflexion",
        "Vérification",
        "Mise en perspective",
        "Recoupement",
        "Synthèse",
        "Préparation de la réponse",
    ]

    private func nextReasoningLabel(in message: Message) -> String {
        let count = message.activities.filter { $0.kind == .reasoning }.count
        return Self.reasoningLabels[count % Self.reasoningLabels.count]
    }

    private func makeAssistantPlaceholder() -> Message {
        var placeholder = Message(role: "assistant", text: "")
        placeholder.activities = [
            Activity(id: "reflexion-\(UUID().uuidString.lowercased())", label: Self.reasoningLabels[0],
                     kind: .reasoning, icon: "reflection", running: true),
        ]
        return placeholder
    }

    /// Ajoute la réflexion à la ligne « Réflexion » en cours, ou en ouvre une nouvelle
    /// (après un outil, la réflexion suivante est une étape distincte).
    private func appendReasoningActivity(_ chunk: String, to message: inout Message, running: Bool) {
        if let j = message.activities.indices.last,
           message.activities[j].kind == .reasoning,
           message.activities[j].running {
            message.activities[j].text += chunk
            if !running { message.activities[j].running = false }
            return
        }
        message.activities.append(
            Activity(id: "reflexion-\(UUID().uuidString.lowercased())", label: nextReasoningLabel(in: message),
                     kind: .reasoning, icon: "reflection", text: chunk, running: running)
        )
    }

    /// Clôt la ligne « Réflexion » en cours (retirée si elle n'a produit aucun texte).
    private func closeRunningReasoning(in message: inout Message) {
        guard let j = message.activities.indices.last,
              message.activities[j].kind == .reasoning,
              message.activities[j].running else { return }
        if message.activities[j].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message.activities.remove(at: j)
        } else {
            message.activities[j].running = false
        }
    }

    /// Fin de flux : plus aucune activité ne tourne, lignes de réflexion vides retirées.
    private func finalizeActivities(in message: inout Message) {
        if !message.cancelled {
            message.activities.removeAll {
                $0.kind == .reasoning && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
        for j in message.activities.indices where message.activities[j].running {
            message.activities[j].running = false
        }
    }

    /// Applique un événement de flux (réflexion, réponse, activités et sous-étapes) au message assistant.
    /// Retourne vrai si un contenu a été appliqué.
    private func applyStreamEvent(_ obj: [String: Any], to session: ChatSession, messageID: UUID,
                                  filter: inout ThinkingTagFilter) -> Bool {
        guard let i = session.messages.firstIndex(where: { $0.id == messageID }) else { return false }
        var changed = false

        // Reclassement : le texte provisoire émis en réflexion était en fait la réponse.
        if let reclass = obj["rreset"] as? String, !reclass.isEmpty {
            if session.messages[i].reasoning.hasSuffix(reclass) {
                session.messages[i].reasoning.removeLast(reclass.count)
            }
            if let j = session.messages[i].activities.indices.last,
               session.messages[i].activities[j].kind == .reasoning,
               session.messages[i].activities[j].text.hasSuffix(reclass) {
                session.messages[i].activities[j].text.removeLast(reclass.count)
                if session.messages[i].activities[j].text.isEmpty {
                    session.messages[i].activities.remove(at: j)
                }
            }
            changed = true
        }
        // Reclassement inverse : la réponse provisoire était en fait de la réflexion.
        // `rshown` = ce qui avait réellement été affiché dans le corps de la réponse ;
        // `rmove` = tout le texte déplacé (y compris le reliquat jamais affiché).
        if let moved = obj["rmove"] as? String, !moved.isEmpty {
            var removeCount = 0
            if let shown = obj["rshown"] as? String {
                if !shown.isEmpty, session.messages[i].text.hasSuffix(shown) {
                    removeCount = shown.count
                }
            } else {
                let current = Array(session.messages[i].text)
                let movedChars = Array(moved)
                while removeCount < current.count, removeCount < movedChars.count,
                      current[current.count - 1 - removeCount] == movedChars[movedChars.count - 1 - removeCount] {
                    removeCount += 1
                }
            }
            if removeCount > 0 { session.messages[i].text.removeLast(removeCount) }
            session.messages[i].reasoning += moved
            appendReasoningActivity(moved, to: &session.messages[i], running: false)
            filter.realign()
            changed = true
        }
        if let r = obj["r"] as? String, !r.isEmpty {
            session.messages[i].reasoning += r
            appendReasoningActivity(r, to: &session.messages[i], running: true)
            changed = true
        }
        if let t = obj["t"] as? String, !t.isEmpty {
            var newReasoning = session.messages[i].reasoning
            var newText = session.messages[i].text
            filter.feed(t, reasoning: &newReasoning, answer: &newText)
            session.messages[i].reasoning = newReasoning
            session.messages[i].text = newText
            closeRunningReasoning(in: &session.messages[i])
            changed = true
        }
        if let label = obj["a"] as? String, !label.isEmpty {
            closeRunningReasoning(in: &session.messages[i])
            let aid = (obj["aid"] as? String) ?? UUID().uuidString.lowercased()
            let detail = (obj["d"] as? String) ?? ""
            let icon = (obj["ic"] as? String) ?? "tool"
            if let j = session.messages[i].activities.firstIndex(where: { $0.id == aid }) {
                session.messages[i].activities[j].args = detail
                session.messages[i].activities[j].icon = icon
            } else {
                // Ancien serveur sans identifiant : l'activité est déjà terminée.
                let running = obj["aid"] != nil
                session.messages[i].activities.append(
                    Activity(id: aid, label: label, icon: icon, args: detail, running: running)
                )
            }
            changed = true
        }
        // Sous-étape d'une activité (ex. « site visité : … »), ajoutée au fil de l'eau.
        if let aid = obj["as"] as? String,
           let j = session.messages[i].activities.firstIndex(where: { $0.id == aid }) {
            let sid = (obj["sid"] as? String) ?? "s\(session.messages[i].activities[j].sublines.count + 1)"
            let icon = (obj["ic"] as? String) ?? session.messages[i].activities[j].icon
            let label = (obj["l"] as? String) ?? ""
            let detail = (obj["d"] as? String) ?? ""
            if !label.isEmpty {
                let sub = ActivitySubline(id: sid, icon: icon, label: label, detail: detail)
                if let k = session.messages[i].activities[j].sublines.firstIndex(where: { $0.id == sid }) {
                    session.messages[i].activities[j].sublines[k] = sub
                } else {
                    session.messages[i].activities[j].sublines.append(sub)
                }
                changed = true
            }
        }
        if let aid = obj["ad"] as? String,
           let j = session.messages[i].activities.firstIndex(where: { $0.id == aid }) {
            session.messages[i].activities[j].running = false
            session.messages[i].activities[j].failed = (obj["ok"] as? Bool == false)
            if let detail = obj["d"] as? String { session.messages[i].activities[j].result = detail }
            changed = true
        }
        return changed
    }

    /// Reprend l'affichage d'une génération encore en cours côté serveur (après fermeture de l'app).
    func resumeIfRunning() async {
        await resumeIfRunning(for: currentSession)
    }

    private func resumeIfRunning(for session: ChatSession) async {
        guard let cid = session.serverID, !session.isWriting, !session.draining else { return }
        guard let active = try? await API.send(ActiveJobReply.self, "GET", "api/jobs/active",
                                               query: "conversationId=\(cid)"),
              let jid = active.jobId else { return }
        // Une autre reprise a pu démarrer pendant l'appel réseau.
        guard !session.isWriting, !session.draining else { return }
        session.draining = true
        // La réponse interrompue (partielle) est remplacée par la reprise, qui rejoue tout depuis le début :
        // on évite ainsi deux bulles pour une seule réponse.
        if let last = session.messages.last, last.role == "assistant" { session.messages.removeLast() }

        let placeholder = makeAssistantPlaceholder()
        let aID = placeholder.id
        session.messages.append(placeholder)
        session.streamingID = aID
        session.isWriting = true
        session.activeJobID = jid
        session.stopRequested = false

        var filter = ThinkingTagFilter()
        func index() -> Int? { session.messages.firstIndex { $0.id == aID } }
        do {
            let req = try API.request("GET", "api/jobs/\(jid)/stream", timeout: 600, query: "from=0")
            let (bytes, _) = try await URLSession.shared.bytes(for: req)
            session.activeTask = bytes.task
            for try await line in bytes.lines {
                if session.stopRequested { break }
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      index() != nil else { continue }
                _ = applyStreamEvent(obj, to: session, messageID: aID, filter: &filter)
                if let title = obj["title"] as? String, !title.isEmpty { session.title = title }
                if let err = obj["error"] as? String { session.errorText = err }
                if obj["done"] as? Bool == true { break }
            }
        } catch {
            // Réseau coupé : la génération reste sur le serveur, on la reprendra au prochain retour.
        }
        if let i = index() {
            var nr = session.messages[i].reasoning
            var nt = session.messages[i].text
            filter.flush(reasoning: &nr, answer: &nt)
            session.messages[i].reasoning = nr
            session.messages[i].text = nt
            finalizeActivities(in: &session.messages[i])
            if nt.isEmpty && nr.isEmpty { session.messages.remove(at: i) }
        }
        session.isWriting = false
        session.streamingID = nil
        session.activeJobID = nil
        session.activeTask = nil
        session.draining = false
        await loadList(silent: true)
        if !session.queue.isEmpty && !session.stopRequested {
            startDrain(session)
        }
    }

    /// Au lancement : ouvre le dernier chat, si l'option est activée (activée par défaut).
    func restoreLastChatIfNeeded() async {
        guard !restoredOnLaunch else { return }
        restoredOnLaunch = true
        let enabled = UserDefaults.standard.object(forKey: AppSettings.openLastChatKey) as? Bool ?? true
        guard enabled, !UserDefaults.standard.bool(forKey: "pendingNewChat"), currentID == nil, messages.isEmpty,
              let last = UserDefaults.standard.string(forKey: Self.lastChatKey),
              let c = conversations.first(where: { $0.id == last }) else { return }
        await open(c)
    }

    /// Supprime les messages en attente de la conversation affichée (et leurs bulles).
    func clearQueue() {
        let session = currentSession
        let ids = Set(session.queue.map { $0.bubbleID })
        session.messages.removeAll { ids.contains($0.id) }
        session.queue = []
        session.errorText = nil
    }

    /// Réessaie la dernière réponse (ou renvoie le dernier message si la réponse n'a pas pu être créée).
    func retryLast() async {
        let session = currentSession
        guard !session.isWriting, !session.draining else { return }
        guard let last = session.messages.last else { return }
        if last.role == "assistant" {
            await retry(messageID: last.id)
        } else if last.role == "user" {
            if let i = session.messages.indices.last {
                session.messages[i].queued = true
                session.queue = session.messages.enumerated()
                    .filter { $0.element.role == "user" && $0.element.queued && $0.offset <= i }
                    .map { Outgoing(bubbleID: $0.element.id, text: $0.element.text) }
            }
            session.errorText = nil
            session.stopRequested = false
            await drainLoop(session, force: true)
        }
    }

    /// Réessaie une réponse de l'IA : retire cette réponse (et la suite) puis relance la génération.
    func retry(messageID: UUID) async {
        let session = currentSession
        guard !session.isWriting, !session.draining else { return }
        guard let aIndex = session.messages.firstIndex(where: { $0.id == messageID && $0.role == "assistant" }),
              let uIndex = session.messages[..<aIndex].lastIndex(where: { $0.role == "user" }) else { return }
        session.messages.removeSubrange(aIndex...)
        session.messages[uIndex].queued = true
        session.queue = session.messages.filter { $0.role == "user" && $0.queued }
            .map { Outgoing(bubbleID: $0.id, text: $0.text) }
        session.errorText = nil
        session.stopRequested = false
        Haptics.play(.navigation)
        await drainLoop(session, force: true)
    }

    /// Modifie un message de l'utilisateur puis renvoie la conversation à partir de ce message.
    /// Fonctionne même si une génération est en cours (dans ce chat ou dans un autre) :
    /// la génération du chat courant est d'abord arrêtée proprement.
    func editAndResend(messageID: UUID, text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let session = currentSession
        guard session.messages.contains(where: { $0.id == messageID && $0.role == "user" }) else { return }

        if session.isWriting || session.draining || session.drainTask != nil {
            stopGeneration(session)
            await waitUntilIdle(session, timeout: 2.0)
        }
        if session.isWriting || session.draining {
            // Dernier recours pour ne jamais bloquer la modification.
            session.activeTask?.cancel()
            session.drainTask?.cancel()
            session.drainTask = nil
            session.draining = false
            session.isWriting = false
            session.streamingID = nil
        }
        await waitUntilServerIdle(session)

        guard let uIndex = session.messages.firstIndex(where: { $0.id == messageID && $0.role == "user" }) else { return }
        session.messages[uIndex].text = clean
        session.messages[uIndex].queued = true
        if uIndex + 1 < session.messages.count { session.messages.removeSubrange((uIndex + 1)...) }
        session.queue = session.messages.filter { $0.role == "user" && $0.queued }
            .map { Outgoing(bubbleID: $0.id, text: $0.text) }
        session.errorText = nil
        session.stopRequested = false
        Haptics.play(.navigation)
        await drainLoop(session, force: true)
    }

    // MARK: - Génération en streaming

    private func stream(_ item: Outgoing, session: ChatSession, busyRetries: Int = 0) async -> Bool {
        // Images : envoyées au serveur une fois, puis référencées par identifiant dans l'historique.
        if let i0 = session.messages.firstIndex(where: { $0.id == item.bubbleID }),
           !session.messages[i0].imageData.isEmpty, session.messages[i0].imageIDs.isEmpty {
            let datas = session.messages[i0].imageData
            var ids: [String] = []
            do {
                for data in datas {
                    let r = try await API.send(ImageUploadReply.self, "POST", "api/images",
                                               body: ["dataUrl": "data:image/jpeg;base64," + data.base64EncodedString()])
                    ids.append(r.id)
                }
            } catch {
                session.errorText = error.localizedDescription
                return false
            }
            if let i1 = session.messages.firstIndex(where: { $0.id == item.bubbleID }) {
                session.messages[i1].imageIDs = ids
            }
        }
        guard let uIndex = session.messages.firstIndex(where: { $0.id == item.bubbleID }) else { return true }
        session.messages[uIndex].queued = false
        session.activeTask = nil
        session.activeJobID = nil
        defer { session.activeTask = nil; session.activeJobID = nil }

        let history: [[String: Any]] = session.messages[0...uIndex]
            .filter { !$0.text.isEmpty && ($0.role == "user" || $0.role == "assistant") }
            .map { m in
                var d: [String: Any] = ["role": m.role, "content": m.text]
                if m.role == "user" && !m.imageIDs.isEmpty { d["images"] = m.imageIDs }
                return d
            }

        let placeholder = makeAssistantPlaceholder()
        let aID = placeholder.id
        session.messages.insert(placeholder, at: uIndex + 1)
        session.streamingID = aID
        defer { if session.streamingID == aID { session.streamingID = nil } }
        func index() -> Int? { session.messages.firstIndex { $0.id == aID } }

        var serverReached = false
        var serverAcked = false
        var gotData = false
        var sawDone = false
        var busyRetry = false
        var shouldReloadList = false
        var filter = ThinkingTagFilter()

        do {
            var body: [String: Any] = ["messages": history]
            if let c = session.serverID { body["conversationId"] = c }
            if let p = session.projectID { body["projectId"] = p }
            body["tier"] = replyTier.rawValue
            let req = try API.request("POST", "api/chat", body: body, timeout: 300)
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            session.activeTask = bytes.task
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                throw APIError(message: "Le serveur a refusé la requête (\(status)).")
            }
            serverReached = true

            for try await line in bytes.lines {
                if session.stopRequested { break }
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                guard index() != nil else { break }

                if obj["ack"] as? Bool == true || obj["conversationId"] != nil {
                    serverAcked = true
                    if let jid = obj["jobId"] as? String { session.activeJobID = jid }
                    if let cid = obj["conversationId"] as? String { adopt(serverID: cid, for: session) }
                }
                if applyStreamEvent(obj, to: session, messageID: aID, filter: &filter) {
                    gotData = true
                }
                if let title = obj["title"] as? String, !title.isEmpty {
                    session.title = title
                    shouldReloadList = true
                }
                if let err = obj["error"] as? String {
                    if err.contains("déjà en cours") && busyRetries < 10 && !session.stopRequested {
                        busyRetry = true
                        break
                    }
                    throw APIError(message: err)
                }
                if obj["done"] as? Bool == true { sawDone = true }
            }

            if let i = index() {
                var newReasoning = session.messages[i].reasoning
                var newText = session.messages[i].text
                filter.flush(reasoning: &newReasoning, answer: &newText)
                session.messages[i].reasoning = newReasoning
                session.messages[i].text = newText
                finalizeActivities(in: &session.messages[i])
                if session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                    session.messages.remove(at: i)
                } else if !busyRetry && !session.stopRequested
                            && session.messages[i].text.isEmpty && !session.messages[i].reasoning.isEmpty {
                    // Le modèle a terminé sa réflexion mais n'a renvoyé aucun texte final : le flux
                    // s'est arrêté proprement (pas d'erreur réseau), donc sans ce message on affichait
                    // juste une bulle « Réflexion » vide, muette, qui donne l'impression que l'app a
                    // planté. Cause la plus probable : une limite de longueur atteinte côté serveur
                    // avant la vraie réponse.
                    session.errorText = "La réponse s'est arrêtée après la réflexion, sans texte final (probablement une limite de longueur atteinte). Réessaie, ou pose une question plus courte."
                    Haptics.play(.warning)
                }
            }
            if busyRetry {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if session.stopRequested { return true }
                return await stream(item, session: session, busyRetries: busyRetries + 1)
            }
            if shouldReloadList || sawDone { await loadList(silent: true) }
            return true
        } catch where session.stopRequested {
            // Arrêt demandé : on garde ce qui a déjà été écrit, sans message d'erreur.
            if let i = index() {
                var r = session.messages[i].reasoning
                var t = session.messages[i].text
                filter.flush(reasoning: &r, answer: &t)
                session.messages[i].reasoning = r
                session.messages[i].text = t
                finalizeActivities(in: &session.messages[i])
                if t.isEmpty && r.isEmpty { session.messages.remove(at: i) }
            }
            return true
        } catch let e as APIError {
            if let i = index(), session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                session.messages.remove(at: i)
            }
            session.errorText = e.localizedDescription
            Haptics.play(.error)
            return true
        } catch let e as URLError {
            let reachedServer = serverReached || serverAcked || gotData

            if reachedServer {
                // Le serveur a déjà reçu/répondu : jamais de faux « en attente ».
                // On tente de récupérer la réponse complète enregistrée côté serveur.
                if await recoverAssistantFromServer(assistantID: aID, userText: item.text, session: session) {
                    session.errorText = nil
                    if shouldReloadList || sawDone { await loadList(silent: true) }
                    return true
                }
                // La génération tourne toujours côté serveur : on garde le texte déjà reçu
                // et on la reprendra au retour dans l'app (pas d'erreur affichée).
                if session.activeJobID != nil {
                    session.errorText = nil
                    return true
                }
                if let i = index() {
                    var newReasoning = session.messages[i].reasoning
                    var newText = session.messages[i].text
                    filter.flush(reasoning: &newReasoning, answer: &newText)
                    session.messages[i].reasoning = newReasoning
                    session.messages[i].text = newText
                    finalizeActivities(in: &session.messages[i])
                    if session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                        session.messages.remove(at: i)
                    }
                }
                session.errorText = "Connexion interrompue avant la fin de la réponse. Tu peux réessayer."
                Haptics.play(.warning)
                return true
            }

            if networkCodes.contains(e.code) {
                if let i = index(), session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                    session.messages.remove(at: i)
                }
                if let ui = session.messages.firstIndex(where: { $0.id == item.bubbleID }) {
                    session.messages[ui].queued = true
                }
                session.errorText = "Pas de connexion : ton message attend le retour du réseau."
                Haptics.play(.warning)
                return false
            }

            // Erreur ambiguë (timeout, connexion perdue avant les en-têtes) : le serveur a pu
            // traiter la requête. On vérifie côté serveur avant de conclure, et on ne marque
            // jamais le message « en attente » dans ce cas.
            if await recoverAssistantFromServer(assistantID: aID, userText: item.text, session: session) {
                session.errorText = nil
                return true
            }
            if let i = index(), session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                session.messages.remove(at: i)
            }
            session.errorText = e.code == .timedOut
                ? "Le serveur met trop de temps à répondre. Réessaie."
                : "Connexion interrompue. Vérifie ta connexion puis réessaie."
            Haptics.play(.warning)
            return true
        } catch {
            if let i = index(), session.messages[i].text.isEmpty && session.messages[i].reasoning.isEmpty {
                session.messages.remove(at: i)
            }
            session.errorText = error.localizedDescription
            Haptics.play(.error)
            return true
        }
    }

    /// Après une coupure réseau, relit la conversation côté serveur pour récupérer la réponse
    /// qui a pu être générée et enregistrée malgré la perte de connexion.
    private func recoverAssistantFromServer(assistantID: UUID, userText: String, session: ChatSession) async -> Bool {
        guard let cid = session.serverID else { return false }
        do {
            let d = try await API.send(ServerConversationDetail.self, "GET", "api/conversations/\(cid)")
            guard let ui = d.messages.lastIndex(where: { $0.role == "user" && $0.content == userText }),
                  ui + 1 < d.messages.count else { return false }
            let answer = d.messages[ui + 1]
            let split = ThinkingText.split(answer.content)
            let storedReasoning = answer.reasoning ?? ""
            let reasoning = [storedReasoning, split.reasoning].filter { !$0.isEmpty }.joined(separator: "\n\n")
            guard answer.role == "assistant",
                  !split.answer.isEmpty || !reasoning.isEmpty else { return false }
            guard let i = session.messages.firstIndex(where: { $0.id == assistantID }) else { return false }
            session.messages[i].text = split.answer
            session.messages[i].reasoning = reasoning
            session.messages[i].activities = reasoning.isEmpty ? [] : [Self.archivedReasoningActivity(reasoning)]
            if let t = d.title, !t.isEmpty { session.title = t }
            await loadList(silent: true)
            return true
        } catch {
            return false
        }
    }
}
