import Foundation
import SwiftUI

/// Une note du système « Notes » — la première des sections prévues au point 7.
struct Note: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var body: String
    var updatedAt: Date

    init(id: String = UUID().uuidString, title: String, body: String = "", updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.updatedAt = updatedAt
    }
}

/// Magasin local des notes, chiffré au repos via `SecureStore`. Fonctionne entièrement
/// hors-ligne : aucune de ces méthodes ne touche le réseau.
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    @Published private(set) var notes: [Note] = []
    private static let storeKey = "notes"

    private init() {
        notes = SecureStore.load(Self.storeKey, as: [Note].self) ?? []
    }

    private func persist() {
        SecureStore.save(Self.storeKey, notes)
    }

    @discardableResult
    func create(title: String, body: String = "") -> Note {
        let note = Note(title: title, body: body)
        notes.insert(note, at: 0)
        persist()
        return note
    }

    func update(_ id: String, title: String? = nil, body: String? = nil) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        if let title { notes[i].title = title }
        if let body { notes[i].body = body }
        notes[i].updatedAt = Date()
        let moved = notes.remove(at: i)
        notes.insert(moved, at: 0)
        persist()
    }

    func delete(_ id: String) {
        notes.removeAll { $0.id == id }
        persist()
    }

    /// Recherche insensible à la casse/accents par titre exact, pour l'intent IA ci-dessous.
    func find(titled title: String) -> Note? {
        let wanted = title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return notes.first {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased() == wanted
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
    /// Point d'entrée pour « ajoute "chocolat, lait, eau, patates" dans ma note "liste pour demain" ».
    /// Ne crée JAMAIS la note tout seul si elle n'existe pas : on renvoie
    /// `.needsDisambiguation` pour que l'UI propose « créer » ou « choisir une autre note ».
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

    /// Appelé une fois l'utilisateur a tranché le cas `.needsDisambiguation` :
    /// soit il crée bien la note demandée, soit il choisit une note existante.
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
