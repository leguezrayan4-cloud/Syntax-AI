import SwiftUI

/// Conteneur racine une fois connecté (compte ou invité) : barre d'onglets en bas pour
/// basculer entre les sections de l'app (point 7). Le Chat reste l'onglet par défaut et
/// n'est pas modifié ; chaque section vit dans son propre fichier, sur le même modèle.
struct AppTabView: View {
    @ObservedObject var app: AppModel
    @State private var selection: Tab = .chat

    enum Tab: Hashable { case chat, notes, reminders, todo }

    var body: some View {
        TabView(selection: $selection) {
            MainView(app: app)
                .tabItem { Label("Chat", systemImage: "message") }
                .tag(Tab.chat)

            ToDoView(embedded: true)
                .tabItem { Label("Tâches", systemImage: "checklist") }
                .tag(Tab.todo)

            RemindersView(embedded: true)
                .tabItem { Label("Rappels", systemImage: "bell") }
                .tag(Tab.reminders)

            NotesView(embedded: true)
                .tabItem { Label("Notes", systemImage: "note.text") }
                .tag(Tab.notes)
        }
        .tint(Term.accent)
    }
}
