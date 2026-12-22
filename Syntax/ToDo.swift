import Foundation

/// Nommé `ToDoItem`/`ToDoStore` (pas `Task`/`TasksView`, déjà pris par les prompts planifiés
/// de l'IA dans Tasks.swift) : une tâche à faire, avec statut et sous-tâches optionnelles,
/// pas forcément liée à une heure précise (contrairement à un Rappel — voir Reminders.swift).
struct ToDoSubItem: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var done: Bool

    init(id: String = UUID().uuidString, title: String, done: Bool = false) {
        self.id = id
        self.title = title
        self.done = done
    }
}

struct ToDoItem: Identifiable, Codable, Equatable {
    enum Priority: String, Codable, CaseIterable { case low, normal, high }

    let id: String
    var title: String
    var done: Bool
    var priority: Priority
    var dueDate: Date?
    var subitems: [ToDoSubItem]
    var updatedAt: Date

    init(
        id: String = UUID().uuidString,
        title: String,
        done: Bool = false,
        priority: Priority = .normal,
        dueDate: Date? = nil,
        subitems: [ToDoSubItem] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.done = done
        self.priority = priority
        self.dueDate = dueDate
        self.subitems = subitems
        self.updatedAt = updatedAt
    }
}

@MainActor
final class ToDoStore: ObservableObject {
    static let shared = ToDoStore()

    @Published private(set) var items: [ToDoItem] = []
    private static let storeKey = "todos"

    private init() {
        items = SecureStore.load(Self.storeKey, as: [ToDoItem].self) ?? []
    }

    private func persist() {
        SecureStore.save(Self.storeKey, items)
    }

    @discardableResult
    func create(title: String, priority: ToDoItem.Priority = .normal, dueDate: Date? = nil) -> ToDoItem {
        let item = ToDoItem(title: title, priority: priority, dueDate: dueDate)
        items.insert(item, at: 0)
        persist()
        return item
    }

    func update(
        _ id: String,
        title: String? = nil,
        done: Bool? = nil,
        priority: ToDoItem.Priority? = nil,
        dueDate: Date?? = nil,
        subitems: [ToDoSubItem]? = nil
    ) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        if let title { items[i].title = title }
        if let done { items[i].done = done }
        if let priority { items[i].priority = priority }
        if let dueDate { items[i].dueDate = dueDate }
        if let subitems { items[i].subitems = subitems }
        items[i].updatedAt = Date()
        persist()
    }

    func addSubitem(_ parentID: String, title: String) {
        guard let i = items.firstIndex(where: { $0.id == parentID }) else { return }
        items[i].subitems.append(ToDoSubItem(title: title))
        items[i].updatedAt = Date()
        persist()
    }

    func delete(_ id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    func find(titled title: String) -> ToDoItem? {
        let wanted = title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return items.first {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased() == wanted
        }
    }
}

/// Même principe que Notes/Rappels : jamais de création ou d'ajout de sous-tâche silencieux
/// sur une correspondance incertaine — on redemande côté UI si le titre n'est pas trouvé.
enum ToDoIntentResult: Equatable {
    case subitemAdded(item: ToDoItem)
    case needsDisambiguation(requestedTitle: String, existingTitles: [String])
}

enum ToDoIntent {
    /// « ajoute "acheter du pain" dans ma tâche "courses" » : ajoute une sous-tâche si la
    /// tâche "courses" existe déjà, sinon demande de créer ou de choisir une autre tâche.
    @MainActor
    static func addSubitem(_ title: String, toItemTitled parent: String, store: ToDoStore = .shared) -> ToDoIntentResult {
        if let existing = store.find(titled: parent) {
            store.addSubitem(existing.id, title: title)
            let updated = store.items.first { $0.id == existing.id } ?? existing
            return .subitemAdded(item: updated)
        }
        return .needsDisambiguation(requestedTitle: parent, existingTitles: store.items.map(\.title))
    }
}
