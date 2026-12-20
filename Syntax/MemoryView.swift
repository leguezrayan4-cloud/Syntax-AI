import SwiftUI

/// Mémoire : notes que Syntax écrit lui-même (et celles que tu ajoutes), stockées dans ton dossier.
struct MemoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [MemoryNote] = []
    @State private var folders: [MemoryFolder] = []
    @State private var selectedFolder: String? = nil
    @State private var newText = ""
    @State private var error: String?
    @State private var pendingDelete: MemoryNote?
    @State private var pendingFolderDelete: MemoryFolder?
    @State private var showNewFolder = false
    @State private var folderName = ""
    @State private var editingNote: MemoryNote?
    @State private var editText = ""
    @State private var editingFolder: MemoryFolder?

    private var visibleNotes: [MemoryNote] { notes.filter { $0.folderId == selectedFolder } }
    private var currentFolderName: String { selectedFolder.flatMap { id in folders.first(where: {$0.id == id})?.name } ?? "Toutes les notes" }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("$ mémoire", systemImage: "brain.head.profile").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button { showNewFolder = true; folderName = "" } label: { Label("Dossier", systemImage: "folder.badge.plus").font(Term.mono(11)) }.foregroundColor(Term.accent)
                    Button("OK") { Haptics.play(.navigation); dismiss() }.font(Term.mono(14)).foregroundColor(Term.accent)
                }
                Text("Organise ta mémoire avec des dossiers et des notes. Syntax peut aussi créer, modifier, déplacer et supprimer ces éléments.")
                    .font(Term.mono(11)).foregroundColor(Term.muted).fixedSize(horizontal: false, vertical: true)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        folderChip("Tout", id: nil)
                        ForEach(folders) { folder in
                            HStack(spacing: 4) {
                                folderChip(folder.name, id: folder.id)
                                Menu {
                                    Button("Renommer", systemImage: "pencil") { editingFolder = folder; folderName = folder.name }
                                    Button("Supprimer le dossier", systemImage: "trash", role: .destructive) { pendingFolderDelete = folder }
                                } label: { Image(systemName: "ellipsis").font(.system(size: 12)).foregroundColor(Term.muted).padding(5) }
                            }.padding(.trailing, 4).background(Term.panel).clipShape(Capsule())
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Ajouter une note…", text: $newText).font(Term.mono(13)).foregroundColor(Term.text).padding(11).background(Term.panel).clipShape(RoundedRectangle(cornerRadius: 10))
                    Button { Task { await add() } } label: { Image(systemName: "plus").foregroundColor(Term.onAccent).frame(width: 40,height: 40).background(Term.accent).clipShape(RoundedRectangle(cornerRadius: 10)) }
                        .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error { Text(error).font(Term.mono(11)).foregroundColor(.orange) }
                HStack { Text(currentFolderName).font(Term.mono(13)).foregroundColor(Term.text); Spacer(); Text("\(visibleNotes.count) note(s)").font(Term.mono(10)).foregroundColor(Term.muted) }
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visibleNotes) { note in
                            HStack(alignment: .top, spacing: 9) {
                                Image(systemName: note.byAI ? "sparkles" : "person.fill").foregroundColor(Term.accent).font(.system(size: 11)).padding(.top, 3)
                                Text(note.text).font(Term.mono(12)).foregroundColor(Term.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                                Menu {
                                    Button("Modifier", systemImage: "pencil") { editingNote = note; editText = note.text }
                                    if !folders.isEmpty {
                                        Menu("Déplacer vers…") {
                                            ForEach(folders) { f in Button(f.name) { Task { await move(note, to: f.id) } } }
                                            Button("À la racine") { Task { await move(note, to: nil) } }
                                        }
                                    }
                                    Button("Supprimer", systemImage: "trash", role: .destructive) { pendingDelete = note }
                                } label: { Image(systemName: "ellipsis.circle").foregroundColor(Term.muted).padding(4) }
                            }.padding(12).background(Term.panel).clipShape(RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).stroke(Term.border, lineWidth: 1))
                        }
                        if visibleNotes.isEmpty { Text("Aucune note dans ce dossier.").font(Term.mono(12)).foregroundColor(Term.muted).padding(24) }
                    }
                }
            }.padding(16)
        }
        .task { await load() }
        .alert("Créer un dossier", isPresented: $showNewFolder) { TextField("Nom du dossier", text: $folderName); Button("Créer") { Task { await createFolder() } }; Button("Annuler", role: .cancel) {} }
        .alert("Renommer le dossier", isPresented: Binding(get: { editingFolder != nil }, set: { if !$0 { editingFolder = nil } })) { TextField("Nom", text: $folderName); Button("Enregistrer") { Task { await renameFolder() } }; Button("Annuler", role: .cancel) { editingFolder = nil } }
        .alert("Modifier la note", isPresented: Binding(get: { editingNote != nil }, set: { if !$0 { editingNote = nil } })) { TextField("Contenu", text: $editText); Button("Enregistrer") { Task { await saveEditedNote() } }; Button("Annuler", role: .cancel) { editingNote = nil } }
        .confirmationDialog("Supprimer cette note ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) { Button("Supprimer", role: .destructive) { if let n = pendingDelete { Task { await remove(n) } }; pendingDelete = nil } }
        .confirmationDialog("Supprimer ce dossier ? Les notes seront conservées à la racine.", isPresented: Binding(get: { pendingFolderDelete != nil }, set: { if !$0 { pendingFolderDelete = nil } }), titleVisibility: .visible) { Button("Supprimer le dossier", role: .destructive) { if let f = pendingFolderDelete { Task { await deleteFolder(f) } }; pendingFolderDelete = nil } }
    }

    private func folderChip(_ title: String, id: String?) -> some View {
        Button { selectedFolder = id } label: { Text(title).font(Term.mono(11)).foregroundColor(selectedFolder == id ? Term.onAccent : Term.text).padding(.horizontal, 12).padding(.vertical, 8).background(selectedFolder == id ? Term.accent : Term.panel).clipShape(Capsule()) }
    }
    private func load() async { do { let r = try await API.send(NotesReply.self, "GET", "api/memory"); notes = r.notes; folders = r.folders ?? []; error = nil } catch { self.error = error.localizedDescription } }
    private func add() async { let t = newText.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; do { notes = try await API.send(NotesReply.self, "POST", "api/memory", body: ["text":t, "folderId":selectedFolder as Any? ?? NSNull()]).notes; newText = ""; ToastCenter.shared.show(.success, "Note ajoutée") } catch { self.error = error.localizedDescription } }
    private func createFolder() async { do { folders = try await API.send(MemoryFoldersReply.self, "POST", "api/memory/folders", body: ["name":folderName]).folders; error = nil } catch let caughtError { self.error = caughtError.localizedDescription } }
    private func renameFolder() async { guard let f = editingFolder else { return }; do { folders = try await API.send(MemoryFoldersReply.self, "PATCH", "api/memory/folders/" + f.id, body: ["name":folderName]).folders; editingFolder = nil } catch let caughtError { self.error = caughtError.localizedDescription } }
    private func deleteFolder(_ f: MemoryFolder) async { do { let r = try await API.send(NotesReply.self, "DELETE", "api/memory/folders/" + f.id); notes = r.notes; folders = r.folders ?? []; if selectedFolder == f.id { selectedFolder = nil } } catch let caughtError { self.error = caughtError.localizedDescription } }
    private func saveEditedNote() async { guard let n = editingNote else { return }; do { notes = try await API.send(NotesReply.self, "PUT", "api/memory/" + n.id, body: ["text":editText]).notes; editingNote = nil } catch let caughtError { self.error = caughtError.localizedDescription } }
    private func move(_ n: MemoryNote, to folder: String?) async { do { notes = try await API.send(NotesReply.self, "PATCH", "api/memory/" + n.id, body: ["folderId":folder as Any? ?? NSNull()]).notes } catch let caughtError { self.error = caughtError.localizedDescription } }
    private func remove(_ n: MemoryNote) async { do { notes = try await API.send(NotesReply.self, "DELETE", "api/memory/" + n.id).notes } catch let caughtError { self.error = caughtError.localizedDescription } }
}

/// Corbeille : conversations supprimées, récupérables pendant 30 jours.
struct TrashView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var conversations: [ServerConversation] = []
    @State private var projects: [ServerProject] = []
    @State private var error: String?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("$ corbeille").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") { dismiss() }.font(Term.mono(16)).foregroundColor(Term.accent)
                }
                Text("Chats et projets supprimés, gardés 30 jours.")
                    .font(Term.mono(12)).foregroundColor(Term.muted)
                if let error {
                    Text("! " + error).font(Term.mono(12)).foregroundColor(.red)
                }
                List {
                    if !projects.isEmpty {
                        Section {
                            ForEach(projects) { project in
                                row(icon: "folder.fill", title: project.name)
                                    .swipeActions(edge: .leading) {
                                        Button { Task { await restoreProject(project) } } label: {
                                            Label("Restaurer", systemImage: "arrow.uturn.backward")
                                        }.tint(Term.ok)
                                    }
                                    .swipeActions {
                                        Button(role: .destructive) { Task { await purgeProject(project) } } label: {
                                            Label("Effacer", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: { label("Projets") }
                    }
                    Section {
                        ForEach(conversations) { c in
                            row(icon: "bubble.left", title: c.title)
                                .swipeActions(edge: .leading) {
                                    Button { Task { await restoreConversation(c) } } label: {
                                        Label("Restaurer", systemImage: "arrow.uturn.backward")
                                    }.tint(Term.ok)
                                }
                                .swipeActions {
                                    Button(role: .destructive) { Task { await purgeConversation(c) } } label: {
                                        Label("Effacer", systemImage: "trash")
                                    }
                                }
                        }
                    } header: { label("Chats") }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .padding(16)
        }
        .task { await load() }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(Term.mono(10)).foregroundColor(Term.muted)
    }

    private func row(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 12)).foregroundColor(Term.accent)
            Text(title).font(Term.mono(14)).foregroundColor(Term.text).lineLimit(1)
        }
        .listRowBackground(Term.panelElevated)
    }

    private func load() async {
        conversations = (try? await API.send(ConversationList.self, "GET", "api/trash"))?.conversations ?? []
        projects = (try? await API.send(ProjectsReply.self, "GET", "api/trash/projects"))?.projects ?? []
    }

    private func restoreConversation(_ c: ServerConversation) async {
        do { _ = try await API.send(OKReply.self, "POST", "api/trash/\(c.id)/restore") }
        catch { self.error = error.localizedDescription }
        await load()
        await vm.loadList(silent: true)
    }

    private func purgeConversation(_ c: ServerConversation) async {
        _ = try? await API.send(OKReply.self, "DELETE", "api/trash/\(c.id)")
        await load()
    }

    private func restoreProject(_ project: ServerProject) async {
        do { _ = try await API.send(OKReply.self, "POST", "api/trash/projects/\(project.id)/restore") }
        catch { self.error = error.localizedDescription }
        await load()
        await vm.loadProjects(silent: true)
    }

    private func purgeProject(_ project: ServerProject) async {
        _ = try? await API.send(OKReply.self, "DELETE", "api/trash/projects/\(project.id)")
        await load()
    }
}
