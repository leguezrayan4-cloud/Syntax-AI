import Foundation
import SwiftUI

/// Dates renvoyées par le serveur (ISO 8601, avec ou sans millisecondes).
enum ServerDate {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain = ISO8601DateFormatter()

    static func parse(_ value: String?) -> Date? {
        guard let value else { return nil }
        return fractional.date(from: value) ?? plain.date(from: value)
    }

    static func string(_ date: Date) -> String {
        fractional.string(from: date)
    }
}

/// Une note de l'app Notes. Stockée sur le serveur ; l'IA peut la lire et la modifier.
struct Note: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var body: String
    var updatedAt: Date
    var folderId: String?
    /// « user » (créée dans l'app) ou « ai » (écrite par l'IA).
    var source: String

    init(id: String = UUID().uuidString, title: String, body: String = "", updatedAt: Date = Date(), folderId: String? = nil, source: String = "user") {
        self.id = id
        self.title = title
        self.body = body
        self.updatedAt = updatedAt
        self.folderId = folderId
        self.source = source
    }
}

struct NoteFolder: Identifiable, Equatable {
    let id: String
    var name: String
}

/// Réponse du serveur pour la mémoire / les notes. Chaque écriture renvoie la liste complète
/// (`notes`), et les opérations sur les dossiers renvoient aussi `folders`.
struct MemoryDTO: Decodable {
    struct NoteDTO: Decodable {
        let id: String
        let title: String?
        let text: String
        let folderId: String?
        let source: String?
        let updatedAt: String?
    }
    struct FolderDTO: Decodable {
        let id: String
        let name: String
    }
    let folders: [FolderDTO]?
    let notes: [NoteDTO]?
}

/// Ancien format local (avant la migration vers le serveur).
private struct LegacyNote: Codable {
    let id: String
    let title: String
    let body: String
    let updatedAt: Date
}

/// Magasin des notes, synchronisé avec le serveur. L'affichage est immédiat (optimiste) ;
/// le serveur confirme ensuite avec la liste complète.
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    @Published private(set) var notes: [Note] = []
    @Published private(set) var folders: [NoteFolder] = []
    @Published private(set) var lastError: String?
    private var pending: [PendingWrite] = []
    private var flushing = false
    var pendingCount: Int { pending.count }
    private static let pendingKey = "pendingNoteWrites"

    private static let legacyKey = "notes"
    private init() {
        pending = SecureStore.load(Self.pendingKey, as: [PendingWrite].self) ?? []
        NetworkMonitor.shared.onReconnect { [weak self] in
            Task { @MainActor in await self?.flushPending() }
        }
    }

    // MARK: - Chargement

    func load() async {
        do {
            let reply = try await API.send(MemoryDTO.self, "GET", "api/memory")
            apply(reply)
            await migrateLegacyIfNeeded()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func apply(_ reply: MemoryDTO) {
        if let folders = reply.folders {
            self.folders = folders.map { NoteFolder(id: $0.id, name: $0.name) }
        }
        if let items = reply.notes {
            notes = items.map { dto in
                let text = dto.text
                let title = (dto.title?.isEmpty == false) ? dto.title! : String(text.prefix(60))
                return Note(id: dto.id, title: title, body: text,
                            updatedAt: ServerDate.parse(dto.updatedAt) ?? Date(),
                            folderId: dto.folderId, source: dto.source ?? "user")
            }
            .sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    /// Une seule fois : envoie au serveur les notes qui étaient stockées sur le téléphone.
    private func migrateLegacyIfNeeded() async {
        guard let legacy = SecureStore.load(Self.legacyKey, as: [LegacyNote].self), !legacy.isEmpty else { return }
        for old in legacy {
            do {
                let reply = try await API.send(MemoryDTO.self, "POST", "api/memory", body: [
                    "id": old.id, "title": old.title, "text": old.body,
                ])
                apply(reply)
            } catch {
                return // on garde l'ancien stockage pour réessayer au prochain lancement
            }
        }
        SecureStore.save(Self.legacyKey, [LegacyNote]())
    }

    // MARK: - Notes

    @discardableResult
    func create(title: String, body: String = "", folderId: String? = nil) -> Note {
        let note = Note(title: title, body: body, folderId: folderId)
        notes.insert(note, at: 0)
        var payload: [String: Any] = ["id": note.id, "title": title, "text": body]
        if let folderId { payload["folderId"] = folderId }
        send("POST", "api/memory", payload)
        return note
    }

    func update(_ id: String, title: String? = nil, body: String? = nil) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        if let title { notes[i].title = title }
        if let body { notes[i].body = body }
        notes[i].updatedAt = Date()
        let moved = notes.remove(at: i)
        notes.insert(moved, at: 0)
        var payload: [String: Any] = [:]
        if let title { payload["title"] = title }
        if let body { payload["text"] = body }
        send("PUT", "api/memory/\(id)", payload)
    }

    func move(_ id: String, toFolder folderId: String?) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].folderId = folderId
        let folderValue: Any = folderId ?? NSNull()
        send("PATCH", "api/memory/\(id)", ["folderId": folderValue])
    }

    func delete(_ id: String) {
        notes.removeAll { $0.id == id }
        send("DELETE", "api/memory/\(id)")
    }

    // MARK: - Dossiers

    func createFolder(named name: String) {
        send("POST", "api/memory/folders", ["name": name])
    }

    func renameFolder(_ id: String, to name: String) {
        if let i = folders.firstIndex(where: { $0.id == id }) { folders[i].name = name }
        send("PATCH", "api/memory/folders/\(id)", ["name": name])
    }

    func deleteFolder(_ id: String) {
        folders.removeAll { $0.id == id }
        send("DELETE", "api/memory/folders/\(id)")
    }

    /// Recherche insensible à la casse/accents par titre exact, pour l'intent IA ci-dessous.
    func find(titled title: String) -> Note? {
        let wanted = title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return notes.first {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased() == wanted
        }
    }

    // MARK: - Envoi au serveur

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) {
        pending.append(PendingWrite(method: method, path: path, body: body))
        persistPending()
        Task { await flushPending() }
    }

    private func persistPending() {
        SecureStore.save(Self.pendingKey, pending)
    }

    /// Envoie les écritures dans l'ordre. Hors ligne, elles restent en file et partent au retour du réseau.
    func flushPending() async {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        while let next = pending.first {
            do {
                let reply = try await API.send(MemoryDTO.self, next.method, next.path, body: next.jsonBody)
                apply(reply)
                pending.removeFirst()
                persistPending()
                lastError = nil
            } catch is URLError {
                lastError = "Hors ligne : \(pending.count) modification(s) en attente."
                return
            } catch {
                // Erreur renvoyée par le serveur : on abandonne cette écriture pour ne pas bloquer la file.
                pending.removeFirst()
                persistPending()
                lastError = error.localizedDescription
            }
        }
    }
}

/// Ce que l'IA doit faire quand on lui dit « ajoute X dans ma note Y » : soit c'est fait,
/// soit la note Y n'existe pas et il faut demander à l'utilisateur quoi faire — jamais
/// deviner silencieusement ou créer une note sans confirmation.
enum NoteIntentResult: Equatable {
    case appended(note: Note)
    case needsDisambiguation(requestedTitle: String, existingTitles: [String])
}

enum NotesIntent {
    /// Point d'entrée pour « ajoute "chocolat, lait" dans ma note "liste pour demain" ».
    /// Ne crée JAMAIS la note tout seul si elle n'existe pas.
    @MainActor
    static func appendText(_ text: String, toNoteTitled title: String, store: NotesStore = .shared) -> NoteIntentResult {
        if let existing = store.find(titled: title) {
            let separator = existing.body.isEmpty ? "" : "\n"
            store.update(existing.id, body: existing.body + separator + text)
            let updated = store.notes.first { $0.id == existing.id } ?? existing
            return .appended(note: updated)
        }
        return .needsDisambiguation(requestedTitle: title, existingTitles: store.notes.map(\.title))
    }

    /// Appelé une fois l'utilisateur a tranché le cas `.needsDisambiguation`.
    @MainActor
    static func resolveDisambiguation(
        createNewTitled newTitle: String?,
        orUseExistingID existingID: String?,
        text: String,
        store: NotesStore = .shared
    ) -> Note? {
        if let existingID, let existing = store.notes.first(where: { $0.id == existingID }) {
            let separator = existing.body.isEmpty ? "" : "\n"
            store.update(existing.id, body: existing.body + separator + text)
            return store.notes.first { $0.id == existingID }
        }
        if let newTitle {
            return store.create(title: newTitle, body: text)
        }
        return nil
    }
}
