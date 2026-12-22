import SwiftUI

/// Section « Notes » : première brique du système multi-apps du point 7.
/// Même identité visuelle que le reste de Syntax (Term, Haptics), 100% hors-ligne.
struct NotesView: View {
    /// `false` quand ouverte en feuille modale (bouton "OK" visible) ; `true` quand c'est
    /// un onglet de la barre du bas (rien à fermer, donc pas de bouton "OK").
    var embedded: Bool = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = NotesStore.shared
    @State private var query = ""
    @State private var showNewNote = false
    @State private var newTitle = ""
    @State private var editing: Note?
    @State private var pendingDelete: Note?

    private var filtered: [Note] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return store.notes }
        let q = query.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return store.notes.filter {
            $0.title.folding(options: .diacriticInsensitive, locale: nil).lowercased().contains(q) ||
            $0.body.folding(options: .diacriticInsensitive, locale: nil).lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 12) {
                header
                searchField
                if filtered.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .padding(16)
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
                            Text(note.title)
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
                        let note = store.create(title: title)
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
