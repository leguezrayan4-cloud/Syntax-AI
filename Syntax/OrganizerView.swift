import SwiftUI

/// Vue unifiée regroupant les tâches à faire et les rappels dans le style éditorial Cadence.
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
                HStack(spacing: 6) {
                    ForEach(Section.allCases) { item in
                        let selected = item == section
                        Button {
                            withAnimation(Motion.crisp) { section = item }
                        } label: {
                            Text(item.rawValue)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(selected ? .white : Term.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule().fill(selected ? Term.accent : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(Capsule().fill(Term.panel))
                .overlay(Capsule().strokeBorder(Term.border, lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                Group {
                    switch section {
                    case .todo:
                        ToDoView(embedded: true)
                    case .reminders:
                        RemindersView(embedded: true)
                    }
                }
                .transition(.opacity)
            }
            .background(Term.background.ignoresSafeArea())
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
