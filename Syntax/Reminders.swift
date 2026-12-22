import Foundation
import UserNotifications
import WidgetKit

/// Un rappel (ponctuel ou répétitif). Stocké sur le serveur, comme les notes.
struct Reminder: Identifiable, Codable, Equatable {
    enum Repeat: String, Codable, CaseIterable {
        case none, daily, weekly
    }

    let id: String
    var title: String
    var date: Date
    var repeats: Repeat
    var done: Bool

    init(id: String = UUID().uuidString, title: String, date: Date, repeats: Repeat = .none, done: Bool = false) {
        self.id = id
        self.title = title
        self.date = date
        self.repeats = repeats
        self.done = done
    }
}

/// Réponse du serveur : chaque écriture renvoie la liste complète des rappels.
private struct RemindersDTO: Decodable {
    struct ItemDTO: Decodable {
        let id: String
        let title: String
        let date: String
        let repeats: String
        let done: Bool
    }
    let reminders: [ItemDTO]
}

/// Ancien format local (avant la migration vers le serveur).
private struct LegacyReminder: Codable {
    let id: String
    let title: String
    let date: Date
    let repeats: Reminder.Repeat
    let done: Bool
}

/// Magasin des rappels, synchronisé avec le serveur. Les notifications sont programmées
/// sur le téléphone à partir de la liste : elles déclenchent même app fermée.
@MainActor
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()

    @Published private(set) var reminders: [Reminder] = []
    @Published private(set) var lastError: String?
    private var pending: [PendingWrite] = []
    private var flushing = false
    var pendingCount: Int { pending.count }
    private static let pendingKey = "pendingReminderWrites"

    private static let legacyKey = "reminders"
    private init() {
        pending = SecureStore.load(Self.pendingKey, as: [PendingWrite].self) ?? []
        NetworkMonitor.shared.onReconnect { [weak self] in
            Task { @MainActor in await self?.flushPending() }
        }
    }

    func requestNotificationPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - Chargement

    func load() async {
        do {
            let reply = try await API.send(RemindersDTO.self, "GET", "api/reminders")
            apply(reply)
            await migrateLegacyIfNeeded()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func apply(_ reply: RemindersDTO) {
        reminders = reply.reminders.compactMap { dto in
            guard let date = ServerDate.parse(dto.date) else { return nil }
            return Reminder(id: dto.id, title: dto.title, date: date,
                            repeats: Reminder.Repeat(rawValue: dto.repeats) ?? .none, done: dto.done)
        }
        .sorted { $0.date < $1.date }
        rescheduleNotifications()
        // Widget : on donne les 3 prochains rappels à venir, et on demande un rafraîchissement.
        let upcoming = reminders.filter { !$0.done }.prefix(3).map {
            WidgetShared.Item(id: $0.id, title: $0.title, date: $0.date)
        }
        WidgetShared.save(upcoming)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Une seule fois : envoie au serveur les rappels qui étaient stockés sur le téléphone.
    private func migrateLegacyIfNeeded() async {
        guard let legacy = SecureStore.load(Self.legacyKey, as: [LegacyReminder].self), !legacy.isEmpty else { return }
        for old in legacy {
            do {
                let reply = try await API.send(RemindersDTO.self, "POST", "api/reminders", body: [
                    "id": old.id, "title": old.title, "date": ServerDate.string(old.date),
                    "repeats": old.repeats.rawValue,
                ])
                apply(reply)
            } catch {
                return
            }
        }
        SecureStore.save(Self.legacyKey, [LegacyReminder]())
    }

    // MARK: - Écritures (optimistes, puis confirmées par le serveur)

    @discardableResult
    func create(title: String, date: Date, repeats: Reminder.Repeat = .none) -> Reminder {
        let reminder = Reminder(title: title, date: date, repeats: repeats)
        reminders.append(reminder)
        reminders.sort { $0.date < $1.date }
        send("POST", "api/reminders", [
            "id": reminder.id, "title": title, "date": ServerDate.string(date), "repeats": repeats.rawValue,
        ])
        return reminder
    }

    func update(_ id: String, title: String? = nil, date: Date? = nil, repeats: Reminder.Repeat? = nil, done: Bool? = nil) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        if let title { reminders[i].title = title }
        if let date { reminders[i].date = date }
        if let repeats { reminders[i].repeats = repeats }
        if let done { reminders[i].done = done }
        reminders.sort { $0.date < $1.date }
        var patch: [String: Any] = [:]
        if let title { patch["title"] = title }
        if let date { patch["date"] = ServerDate.string(date) }
        if let repeats { patch["repeats"] = repeats.rawValue }
        if let done { patch["done"] = done }
        send("PATCH", "api/reminders/\(id)", patch)
    }

    func delete(_ id: String) {
        reminders.removeAll { $0.id == id }
        send("DELETE", "api/reminders/\(id)")
    }

    /// Recherche insensible à la casse/accents par titre exact, pour l'intent IA.
    func find(titled title: String) -> Reminder? {
        let wanted = title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return reminders.first {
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
                let reply = try await API.send(RemindersDTO.self, next.method, next.path, body: next.jsonBody)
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

    // MARK: - Notifications locales (fonctionnent app fermée, sans serveur ni Apple Push)

    /// Reprogramme toutes les notifications à partir de la liste confirmée par le serveur.
    private func rescheduleNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for reminder in reminders where !reminder.done {
            schedule(reminder, on: center)
        }
    }

    private func schedule(_ reminder: Reminder, on center: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = "Rappel"
        content.body = reminder.title
        content.sound = .default

        let trigger: UNNotificationTrigger
        switch reminder.repeats {
        case .none:
            guard reminder.date.timeIntervalSinceNow > 0 else { return }
            trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date),
                repeats: false
            )
        case .daily:
            trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.hour, .minute], from: reminder.date), repeats: true)
        case .weekly:
            trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.weekday, .hour, .minute], from: reminder.date), repeats: true)
        }
        center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }
}

/// Même principe que `NotesIntent` : l'IA ne crée jamais un rappel en doublon silencieusement.
enum ReminderIntentResult: Equatable {
    case created(reminder: Reminder)
    case needsDisambiguation(requestedTitle: String, existingTitles: [String])
}

enum RemindersIntent {
    @MainActor
    static func create(title: String, date: Date, repeats: Reminder.Repeat = .none, store: ReminderStore = .shared) -> ReminderIntentResult {
        if let existing = store.find(titled: title), !existing.done {
            return .needsDisambiguation(requestedTitle: title, existingTitles: store.reminders.map(\.title))
        }
        let reminder = store.create(title: title, date: date, repeats: repeats)
        return .created(reminder: reminder)
    }
}
