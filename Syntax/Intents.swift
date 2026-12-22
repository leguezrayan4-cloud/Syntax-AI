import AppIntents

/// « Nouvelle conversation avec Syntax » : ouvre l'app sur un nouveau chat.
struct NewSyntaxChatIntent: AppIntent {
    static var title: LocalizedStringResource = "Nouvelle conversation"
    static var description = IntentDescription("Ouvre Syntax sur un nouveau chat.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "pendingNewChat")
        return .result()
    }
}

/// « Ajoute à ma note Liste avec Syntax » : ajoute du texte à une note existante.
struct AddToNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Ajouter à une note"
    static var description = IntentDescription("Ajoute du texte à une note de Syntax.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Texte")
    var text: String

    @Parameter(title: "Titre de la note")
    var noteTitle: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch NotesIntent.appendText(text, toNoteTitled: noteTitle) {
        case .appended:
            return .result(dialog: "C'est ajouté dans « \(noteTitle) ».")
        case .needsDisambiguation:
            return .result(dialog: "Je ne trouve pas la note « \(noteTitle) ». Crée-la d'abord dans Syntax.")
        }
    }
}

/// « Rappelle-moi d'appeler le dentiste avec Syntax » : crée un rappel à une date précise.
struct CreateReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Créer un rappel"
    static var description = IntentDescription("Crée un rappel dans Syntax.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Rappel")
    var reminderTitle: String

    @Parameter(title: "Date et heure")
    var date: Date

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch RemindersIntent.create(title: reminderTitle, date: date) {
        case .created:
            return .result(dialog: "Rappel créé : « \(reminderTitle) ».")
        case .needsDisambiguation:
            return .result(dialog: "Un rappel du même nom existe déjà dans Syntax.")
        }
    }
}

struct SyntaxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewSyntaxChatIntent(),
            phrases: [
                "Nouvelle conversation avec \(.applicationName)",
                "Ouvre un nouveau chat dans \(.applicationName)",
            ],
            shortTitle: "Nouveau chat",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: AddToNoteIntent(),
            phrases: [
                "Ajoute à une note avec \(.applicationName)",
                "Ajoute dans ma note avec \(.applicationName)",
            ],
            shortTitle: "Ajouter à une note",
            systemImageName: "note.text"
        )
        AppShortcut(
            intent: CreateReminderIntent(),
            phrases: [
                "Rappelle-moi avec \(.applicationName)",
                "Crée un rappel avec \(.applicationName)",
            ],
            shortTitle: "Créer un rappel",
            systemImageName: "bell"
        )
    }
}
