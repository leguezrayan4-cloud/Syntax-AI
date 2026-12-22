import Foundation
import UserNotifications

/// Un rappel ponctuel (ou répétitif) : une seule action, déclenchée à une heure précise,
/// via une vraie notification locale — fonctionne même app fermée, sans serveur.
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

/// Magasin local des rappels (chiffré via `SecureStore`) + planification des notifications.
/// Tout est local : aucune de ces méthodes n'a besoin de réseau.
@MainActor
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()

    @Published private(set) var reminders: [Reminder] = []
    private static let storeKey = "reminders"

    private init() {
        reminders = SecureStore.load(Self.storeKey, as: [Reminder].self) ?? []
    }

    private func persist() {
        SecureStore.save(Self.storeKey, reminders)
    }

    func requestNotificationPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @discardableResult
    func create(title: String, date: Date, repeats: Reminder.Repeat = .none) -> Reminder {
        let reminder = Reminder(title: title, date: date, repeats: repeats)
        reminders.append(reminder)
        reminders.sort { $0.date < $1.date }
        persist()
        schedule(reminder)
        return reminder
    }

    func update(_ id: String, title: String? = nil, date: Date? = nil, repeats: Reminder.Repeat? = nil, done: Bool? = nil) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        if let title { reminders[i].title = title }
        if let date { reminders[i].date = date }
        if let repeats { reminders[i].repeats = repeats }
        if let done { reminders[i].done = done }
        reminders.sort { $0.date < $1.date }
        persist()
        cancelNotification(id)
        if reminders[i].done == false { schedule(reminders[i]) }
    }

    func delete(_ id: String) {
        reminders.removeAll { $0.id == id }
        persist()
        cancelNotification(id)
    }

    /// Recherche insensible à la casse/accents par titre exact, pour l'intent IA ci-dessous.
    func find(titled title: String) -> Reminder? {
        let wanted = title.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return reminders.first {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased() == wanted
        }
    }

    // MARK: - Notifications locales (fonctionnent app fermée, sans serveur ni Apple Push)

    private func schedule(_ reminder: Reminder) {
        guard !reminder.done else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rappel"
        content.body = reminder.title
        content.sound = .default

        let trigger: UNNotificationTrigger
        switch reminder.repeats {
        case .none:
            let interval = reminder.date.timeIntervalSinceNow
            guard interval > 0 else { return }
            trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date),
                repeats: false
            )
        case .daily:
            let comps = Calendar.current.dateComponents([.hour, .minute], from: reminder.date)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        case .weekly:
            let comps = Calendar.current.dateComponents([.weekday, .hour, .minute], from: reminder.date)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        }

        let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    private func cancelNotification(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}

/// Même principe que `NotesIntent` : l'IA ne crée jamais un rappel en devinant une heure
/// ambiguë ou un titre dupliqué silencieusement — elle redemande si besoin côté UI.
enum ReminderIntentResult: Equatable {
    case created(reminder: Reminder)
    case needsDisambiguation(requestedTitle: String, existingTitles: [String])
}

enum RemindersIntent {
    /// « Rappelle-moi d'appeler le dentiste à 14h » : si un rappel du même titre existe déjà
    /// et n'est pas terminé, on demande confirmation avant d'en créer un doublon.
    @MainActor
    static func create(title: String, date: Date, repeats: Reminder.Repeat = .none, store: ReminderStore = .shared) -> ReminderIntentResult {
        if let existing = store.find(titled: title), !existing.done {
            return .needsDisambiguation(requestedTitle: title, existingTitles: store.reminders.map(\.title))
        }
        let reminder = store.create(title: title, date: date, repeats: repeats)
        return .created(reminder: reminder)
    }
}
