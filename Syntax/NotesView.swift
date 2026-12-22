import SwiftUI

/// Section « Notes » : première brique du système multi-apps du point 7.
/// Même identité visuelle que le reste de Syntax (Term, Haptics), 100% hors-ligne.
struct NotesView: View {
    /// `false` quand ouverte en feuille modale (bouton "OK" visible) ; `true` quand c'est
    /// un onglet de la barre du bas (rien à fermer, donc pas de bouton "OK").
    var embedded: Bool = false
    /// Ouvre directement cette note (utilisé par la recherche unifiée).
    var focusID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = NotesStore.shared
    @State private var query = ""
    @State private var showNewNote = false
    @State private var newTitle = ""
    @State private var editing: Note?
    @State private var pendingDelete: Note?
    @State private var selectedFolder: String?
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renamingFolder: NoteFolder?
    @State private var renameText = ""

    private var filtered: [Note] {
        let inFolder = selectedFolder == nil ? store.notes : store.notes.filter { $0.folderId == selectedFolder }
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return inFolder }
        let q = query.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return inFolder.filter {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased().contains(q) ||
            $0.body.folding(options: .diacriticInsensitive, locale: nil).lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 12) {
                header
                if let message = store.lastError {
                    Text(message).font(.system(size: 12)).foregroundColor(Term.muted)
                }
                folderBar
                searchField
                if filtered.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .padding(16)
        }
        .task {
            await store.load()
            if let focusID, let note = store.notes.first(where: { $0.id == focusID }) { editing = note }
        }
        .sheet(isPresented: $showNewNote) { newNoteSheet }
        .sheet(item: $editing) { note in NoteEditorSheet(note: note, store: store) }
        .alert("Supprimer cette note ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                if let p = pendingDelete { store.delete(p.id) }
                pendingDelete = nil
            }
        } message: {
            Text("Cette action est définitive.")
        }
    }

    /// Barre des dossiers : « Toutes », chaque dossier, et créer un dossier.
    private var folderBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                folderChip("Toutes", id: nil)
                ForEach(store.folders) { folder in
                    folderChip(folder.name, id: folder.id)
                        .contextMenu {
                            Button { renamingFolder = folder; renameText = folder.name } label: { Label("Renommer", systemImage: "pencil") }
                            Button(role: .destructive) {
                                if selectedFolder == folder.id { selectedFolder = nil }
                                store.deleteFolder(folder.id)
                            } label: { Label("Supprimer le dossier", systemImage: "trash") }
                        }
                }
                Button { showNewFolder = true } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Term.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                }
                .accessibilityLabel("Nouveau dossier")
            }
        }
        .alert("Renommer le dossier", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
            TextField("Nom du dossier", text: $renameText)
            Button("Annuler", role: .cancel) { renamingFolder = nil }
            Button("OK") {
                if let folder = renamingFolder {
                    let name = renameText.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { store.renameFolder(folder.id, to: name) }
                }
                renamingFolder = nil
            }
        }
        .alert("Nouveau dossier", isPresented: $showNewFolder) {
            TextField("Nom du dossier", text: $newFolderName)
            Button("Annuler", role: .cancel) { newFolderName = "" }
            Button("Créer") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.createFolder(named: name) }
                newFolderName = ""
            }
        }
    }

    private func folderChip(_ title: String, id: String?) -> some View {
        Button {
            Haptics.play(.navigation)
            selectedFolder = id
        } label: {
            Text(title)
                .font(Term.mono(12))
                .foregroundColor(selectedFolder == id ? Term.onAccent : Term.text)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(selectedFolder == id ? Term.accent : Term.panel)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Term.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Texte partagé : titre puis contenu.
    private func shareText(_ note: Note) -> String {
        note.title.isEmpty ? note.body : (note.body.isEmpty ? note.title : note.title + "\n\n" + note.body)
    }

    private var header: some View {
        HStack {
            Label("Notes", systemImage: "note.text")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(Term.accent)
            Spacer()
            Button {
                Haptics.play(.navigation)
                newTitle = ""
                showNewNote = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Term.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Term.accent))
            }
            .accessibilityLabel("Nouvelle note")
            if !embedded {
                Button("OK") {
                    Haptics.play(.navigation)
                    dismiss()
                }
                .font(Term.mono(14))
                .foregroundColor(Term.accent)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Term.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(Term.muted)
            TextField("rechercher une note…", text: $query)
                .font(Term.mono(14))
                .foregroundColor(Term.text)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Term.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "note.text")
                .font(.system(size: 34))
                .foregroundColor(Term.muted)
            Text(query.isEmpty ? "Aucune note pour l'instant." : "Aucun résultat.")
                .font(Term.mono(13))
                .foregroundColor(Term.muted)
            Spacer()
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(filtered) { note in
                    Button {
                        Haptics.play(.navigation)
                        editing = note
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            (Text(note.title) + Text(note.source == "ai" ? "  ·  écrit par Syntax" : "")
                                .font(.system(size: 11)).foregroundColor(Term.accent))
                                .font(Term.mono(15).weight(.semibold))
                                .foregroundColor(Term.text)
                            if !note.body.isEmpty {
                                Text(note.body)
                                    .font(Term.mono(12))
                                    .foregroundColor(Term.muted)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = note } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Menu {
                            Button { store.move(note.id, toFolder: nil) } label: { Label("Aucun dossier", systemImage: "tray") }
                            ForEach(store.folders) { folder in
                                Button { store.move(note.id, toFolder: folder.id) } label: { Label(folder.name, systemImage: "folder") }
                            }
                        } label: { Label("Déplacer dans…", systemImage: "folder") }
                        ShareLink(item: shareText(note)) { Label("Partager", systemImage: "square.and.arrow.up") }
                        Button { editing = note } label: { Label("Modifier", systemImage: "pencil") }
                        Button(role: .destructive) { pendingDelete = note } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var newNoteSheet: some View {
        NavigationStack {
            Form {
                TextField("titre de la note", text: $newTitle)
            }
            .navigationTitle("Nouvelle note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { showNewNote = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Créer") {
                        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        let note = store.create(title: title, folderId: selectedFolder)
                        showNewNote = false
                        editing = note
                    }
                    .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.height(160)])
    }
}

private struct NoteEditorSheet: View {
    let note: Note
    @ObservedObject var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var noteBody: String

    init(note: Note, store: NotesStore) {
        self.note = note
        self.store = store
        _title = State(initialValue: note.title)
        _noteBody = State(initialValue: note.body)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Titre") { TextField("titre", text: $title) }
                Section("Contenu") {
                    TextEditor(text: $noteBody).frame(minHeight: 200)
                }
            }
            .navigationTitle("Modifier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { save(); dismiss() }
                }
            }
            .onDisappear { save() }
        }
    }

    private func save() {
        store.update(note.id, title: title, body: noteBody)
    }
}
