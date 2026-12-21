import SwiftUI

/// Mémoire : notes que Syntax écrit lui-même (et celles que tu ajoutes), stockées dans ton dossier.
struct MemoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [MemoryNote] = []
    @State private var newText = ""
    @State private var error: String?
    @State private var pendingDelete: MemoryNote?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Mémoire", systemImage: "brain.head.profile")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") {
                        Haptics.play(.navigation)
                        dismiss()
                    }
                    .font(Term.mono(14))
                    .foregroundColor(Term.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Term.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Text("Syntax note de lui-même ce qui est utile à retenir de toi, le corrige quand ça change et l'oublie si tu le lui demandes. Tu peux aussi ajouter ou supprimer des notes ici.")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundColor(Term.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    TextField("ajouter une note…", text: $newText)
                        .font(Term.mono(14))
                        .foregroundColor(Term.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
                    Button {
                        Haptics.play(.navigation)
                        Task { await add() }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Term.onAccent)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.accent))
                    }
                    .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                    .accessibilityLabel("Ajouter la note")
                }

                if let error {
                    errorBanner(error)
                }

                if notes.isEmpty {
                    Spacer(minLength: 10)
                    VStack(spacing: 8) {
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 28))
                            .foregroundColor(Term.muted)
                        Text("Aucune note pour l'instant")
                            .font(Term.mono(14))
                            .foregroundColor(Term.text)
                        Text("Parle-lui de toi (ton prénom, ton travail, tes goûts) : il notera ici ce qui compte.")
                            .font(Term.mono(11))
                            .foregroundColor(Term.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(notes) { note in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: note.byAI ? "sparkles" : "person.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(Term.accent)
                                        .frame(width: 14)
                                        .padding(.top, 2)
                                        .accessibilityLabel(note.byAI ? "Écrite par Syntax" : "Écrite par toi")
                                    Text(note.text)
                                        .font(Term.mono(13))
                                        .foregroundColor(Term.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                    Button {
                                        Haptics.play(.warning)
                                        pendingDelete = note
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(Term.danger)
                                            .frame(width: 28, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.danger.opacity(0.1)))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Supprimer la note")
                                }
                                .padding(12)
                                .background(Term.panel)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
            .padding(16)
        }
        .task { await load() }
        .confirmationDialog("Supprimer cette note ?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let note = pendingDelete {
                    pendingDelete = nil
                    Task { await remove(note) }
                }
            }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Elle ne sera plus utilisée par Syntax.")
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
            Text(message)
                .font(Term.mono(12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundColor(.orange)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.1)))
    }

    private func load() async {
        do {
            notes = try await API.send(NotesReply.self, "GET", "api/memory").notes
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add() async {
        let text = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            notes = try await API.send(NotesReply.self, "POST", "api/memory", body: ["text": text]).notes
            newText = ""
            error = nil
            ToastCenter.shared.show(.success, "Note ajoutée")
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }

    private func remove(_ note: MemoryNote) async {
        do {
            notes = try await API.send(NotesReply.self, "DELETE", "api/memory/" + note.id).notes
            error = nil
            ToastCenter.shared.show(.success, "Note supprimée")
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }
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
        // Erreur affichée au lieu d'une liste vide silencieuse (session expirée, serveur éteint...).
        do {
            conversations = try await API.send(ConversationList.self, "GET", "api/trash").conversations
        } catch {
            self.error = error.localizedDescription
        }
        do {
            projects = try await API.send(ProjectsReply.self, "GET", "api/trash/projects").projects
        } catch {
            self.error = error.localizedDescription
        }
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
