import Foundation

/// Données partagées entre l'app Syntax et son widget.
/// À cocher dans les DEUX cibles Xcode (app et widget) : Target Membership.
enum WidgetShared {
    /// Doit correspondre à l'entitlement App Groups défini dans project.yml (app et widget).
    static let appGroupID = "group.com.leguezrayan.syntax"
    static let key = "widget.reminders"

    struct Item: Codable, Identifiable, Equatable {
        let id: String
        let title: String
        let date: Date
    }

    static func save(_ items: [Item]) {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: key)
    }

    static func load() -> [Item] {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: key),
              let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
        return items
    }
}
