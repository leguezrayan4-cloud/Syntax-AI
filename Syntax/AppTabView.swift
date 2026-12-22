import SwiftUI

/// Conteneur racine une fois connecté (compte ou invité) : barre d'onglets simplifiée
/// à 3 sections : Chat, Organisation (tâches + rappels) et Notes.
struct AppTabView: View {
    @ObservedObject var app: AppModel
    @State private var selection: Tab = .chat

    enum Tab: Hashable { case chat, organizer, notes }

    var body: some View {
        TabView(selection: $selection) {
            MainView(app: app)
                .tabItem { Label("Chat", systemImage: "message") }
                .tag(Tab.chat)

            OrganizerView(embedded: true)
                .tabItem { Label("Organisation", systemImage: "checklist") }
                .tag(Tab.organizer)

            NotesView(embedded: true)
                .tabItem { Label("Notes", systemImage: "note.text") }
                .tag(Tab.notes)
        }
        .tint(Term.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text("v\(AppVersion.current)")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(Term.muted.opacity(0.45))
                .allowsHitTesting(false)
                .padding(.bottom, 1)
        }
    }
}
