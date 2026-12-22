import WidgetKit
import SwiftUI

/// Widget « Rappels » : les prochains rappels de Syntax sur l'écran d'accueil.
/// Cible : une « Widget Extension » ajoutée au projet dans Xcode (voir LISEZMOI.md).
struct RemindersEntry: TimelineEntry {
    let date: Date
    let items: [WidgetShared.Item]
}

struct RemindersProvider: TimelineProvider {
    func placeholder(in context: Context) -> RemindersEntry {
        RemindersEntry(date: Date(), items: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (RemindersEntry) -> Void) {
        completion(RemindersEntry(date: Date(), items: WidgetShared.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RemindersEntry>) -> Void) {
        let entry = RemindersEntry(date: Date(), items: WidgetShared.load())
        // Rafraîchi au plus tard toutes les 30 minutes ; l'app le force aussi à chaque changement.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct RemindersWidgetView: View {
    let entry: RemindersEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Rappels", systemImage: "bell.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.red)
            if entry.items.isEmpty {
                Text("Aucun rappel à venir")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            ForEach(entry.items.prefix(3)) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    Text(item.date, style: .time)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct SyntaxRemindersWidget: Widget {
    let kind = "SyntaxRemindersWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RemindersProvider()) { entry in
            RemindersWidgetView(entry: entry)
        }
        .configurationDisplayName("Rappels Syntax")
        .description("Tes prochains rappels sur l'écran d'accueil.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct SyntaxWidgetBundle: WidgetBundle {
    var body: some Widget {
        SyntaxRemindersWidget()
    }
}
