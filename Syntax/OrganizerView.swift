import SwiftUI

/// Vue unifiée regroupant les tâches à faire (ToDoView) et les rappels (RemindersView)
/// sous un même onglet avec sélecteur segmenté.
struct OrganizerView: View {
    enum Section: String, CaseIterable, Identifiable {
        case todo = "À faire"
        case reminders = "Rappels"
        var id: String { rawValue }
    }

    var embedded: Bool = false
    @State private var section: Section = .todo

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $section) {
                    ForEach(Section.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch section {
                case .todo:
                    ToDoView(embedded: true)
                case .reminders:
                    RemindersView(embedded: true)
                }
            }
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
