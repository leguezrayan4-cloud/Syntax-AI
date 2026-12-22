import SwiftUI

private struct TrashConversationItem: Decodable, Identifiable {
    let id: String
    let title: String?
    let deletedAt: String?
}

private struct TrashConversationsReply: Decodable {
    let conversations: [TrashConversationItem]
}

private struct TrashProjectItem: Decodable, Identifiable {
    let id: String
    let name: String?
    let deletedAt: String?
}

private struct TrashProjectsReply: Decodable {
    let projects: [TrashProjectItem]
}

/// Corbeille (conversations et projets supprimés) — restaurables pendant 30 jours.
struct TrashView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case conversations = "Conversations"
        case projects = "Projets"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .conversations
    @State private var conversations: [TrashConversationItem] = []
    @State private var projects: [TrashProjectItem] = []
    @State private var loading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabSwitcher
                content
            }
            .background(Term.background.ignoresSafeArea())
            .navigationTitle("Corbeille")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                        .foregroundStyle(Term.accent)
                }
            }
            .task { await loadAll() }
        }
    }

    private var tabSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(Tab.allCases) { item in
                let selected = item == tab
                Button {
                    withAnimation(Motion.crisp) { tab = item }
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
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            Spacer()
            ProgressView()
                .tint(Term.accent)
            Spacer()
        } else if let err = errorMessage {
            Spacer()
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(Term.danger)
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(Term.muted)
                    .multilineTextAlignment(.center)
                Button("Réessayer") {
                    Task { await loadAll() }
                }
                .buttonStyle(ActionChipButtonStyle(active: true))
            }
            .padding(24)
            Spacer()
        } else {
            switch tab {
            case .conversations:
                listView(emptyIcon: "trash", emptyText: "Aucune conversation dans la corbeille.") {
                    ForEach(conversations) { item in
                        rowCard(
                            title: item.title ?? "Sans titre",
                            onRestore: { await restoreConversation(item.id) },
                            onDelete: { await deleteConversation(item.id) }
                        )
                    }
                } isEmpty: {
                    conversations.isEmpty
                }
            case .projects:
                listView(emptyIcon: "folder", emptyText: "Aucun projet dans la corbeille.") {
                    ForEach(projects) { item in
                        rowCard(
                            title: item.name ?? "Projet sans nom",
                            onRestore: { await restoreProject(item.id) },
                            onDelete: { await deleteProject(item.id) }
                        )
                    }
                } isEmpty: {
                    projects.isEmpty
                }
            }
        }
    }

    @ViewBuilder
    private func listView<Rows: View>(
        emptyIcon: String,
        emptyText: String,
        @ViewBuilder rows: () -> Rows,
        isEmpty: () -> Bool
    ) -> some View {
        if isEmpty() {
            Spacer()
            VStack(spacing: 10) {
                Image(systemName: emptyIcon)
                    .font(.title2)
                    .foregroundStyle(Term.muted)
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(Term.muted)
            }
            .padding(24)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    rows()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .refreshable { await loadAll() }
        }
    }

    private func rowCard(
        title: String,
        onRestore: @escaping () async -> Void,
        onDelete: @escaping () async -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Term.text)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                Task { await onRestore() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Term.ok)
                    .squareChip(34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Restaurer")

            Button {
                Task { await onDelete() }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Term.danger)
                    .squareChip(34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Supprimer définitivement")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Term.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Term.border, lineWidth: 1)
        )
    }

    // MARK: - API

    private func loadAll() async {
        loading = true
        errorMessage = nil
        do {
            async let convsReply = API.send(TrashConversationsReply.self, "GET", "/api/trash")
            async let projsReply = API.send(TrashProjectsReply.self, "GET", "/api/trash/projects")
            let (c, p) = try await (convsReply, projsReply)
            conversations = c.conversations
            projects = p.projects
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func restoreConversation(_ id: String) async {
        do {
            _ = try await API.send(OKReply.self, "POST", "/api/trash/\(id)/restore")
            withAnimation(Motion.crisp) {
                conversations.removeAll { $0.id == id }
            }
            Haptics.play(.success)
            ToastCenter.shared.show(.success, "Conversation restaurée")
            await vm.refreshAll()
        } catch {
            ToastCenter.shared.show(.error, error.localizedDescription)
        }
    }

    private func deleteConversation(_ id: String) async {
        do {
            _ = try await API.send(OKReply.self, "DELETE", "/api/trash/\(id)")
            withAnimation(Motion.crisp) {
                conversations.removeAll { $0.id == id }
            }
            Haptics.play(.warning)
        } catch {
            ToastCenter.shared.show(.error, error.localizedDescription)
        }
    }

    private func restoreProject(_ id: String) async {
        do {
            _ = try await API.send(OKReply.self, "POST", "/api/trash/projects/\(id)/restore")
            withAnimation(Motion.crisp) {
                projects.removeAll { $0.id == id }
            }
            Haptics.play(.success)
            ToastCenter.shared.show(.success, "Projet restauré")
            await vm.refreshAll()
        } catch {
            ToastCenter.shared.show(.error, error.localizedDescription)
        }
    }

    private func deleteProject(_ id: String) async {
        do {
            _ = try await API.send(OKReply.self, "DELETE", "/api/trash/projects/\(id)")
            withAnimation(Motion.crisp) {
                projects.removeAll { $0.id == id }
            }
            Haptics.play(.warning)
        } catch {
            ToastCenter.shared.show(.error, error.localizedDescription)
        }
    }
}
