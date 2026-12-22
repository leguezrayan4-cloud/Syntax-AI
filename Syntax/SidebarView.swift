import SwiftUI
import Foundation

/// Panneau latéral gauche : projets, conversations (appui long = menu avec icônes),
/// mémoire, corbeille, compte et réglages. L'actualisation se fait en silence.
struct SidebarView: View {
    @ObservedObject var vm: ChatViewModel
    @ObservedObject var app: AppModel
    let onClose: () -> Void
    let onSettings: () -> Void
    let onTrash: () -> Void
    let onNotes: () -> Void
    let onOpenNote: (String) -> Void
    let onOpenTask: (String) -> Void
    let onOpenReminder: (String) -> Void
    @ObservedObject private var notesStore = NotesStore.shared
    @ObservedObject private var todoStore = ToDoStore.shared
    @ObservedObject private var reminderStore = ReminderStore.shared

    @State private var search = ""
    @State private var openedProjectID: String?
    @State private var showAccount = false
    @State private var membersProject: ServerProject?

    // Un seul système d'alerte / confirmation à la fois (évite les conflits SwiftUI).
    @State private var activeAlert: ActiveAlert?
    @State private var alertText = ""

    private enum ActiveAlert: Identifiable {
        case newProject(ServerConversation?)
        case renameConversation(ServerConversation)
        case renameProject(ServerProject)

        var id: String {
            switch self {
            case .newProject(let c): return "new-\(c?.id ?? "empty")"
            case .renameConversation(let c): return "rename-c-\(c.id)"
            case .renameProject(let p): return "rename-p-\(p.id)"
            }
        }
    }

    @State private var deleteTarget: DeleteTarget?

    private enum DeleteTarget {
        case conversation(ServerConversation)
        case project(ServerProject)
    }

    private var openedProject: ServerProject? {
        guard let id = openedProjectID else { return nil }
        return vm.projects.first { $0.id == id }
    }

    private var trimmedSearch: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var isSearching: Bool { !trimmedSearch.isEmpty }

    private func ordered(_ list: [ServerConversation]) -> [ServerConversation] {
        list.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return (a.updatedAt ?? "") > (b.updatedAt ?? "")
        }
    }

    private func matches(_ c: ServerConversation) -> Bool {
        trimmedSearch.isEmpty || c.title.localizedCaseInsensitiveContains(trimmedSearch)
    }

    private var looseConversations: [ServerConversation] {
        ordered(vm.conversations.filter { $0.projectId == nil && matches($0) })
    }

    private func textMatches(_ s: String) -> Bool {
        s.localizedCaseInsensitiveContains(trimmedSearch)
    }
    /// Recherche unifiée : notes, tâches et rappels qui correspondent à la recherche.
    private var noteResults: [Note] {
        notesStore.notes.filter { textMatches($0.title) || textMatches($0.body) }
    }
    private var taskResults: [ToDoItem] {
        todoStore.items.filter { textMatches($0.title) }
    }
    private var reminderResults: [Reminder] {
        reminderStore.reminders.filter { textMatches($0.title) }
    }

    private var searchResults: [ServerConversation] {
        ordered(vm.conversations.filter(matches))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            topBar
            if let project = openedProject {
                projectView(project)
            } else {
                generalView
            }
            accountBottomRow
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
        .background(Term.panel.ignoresSafeArea())
        .overlay(Rectangle().fill(Term.border).frame(width: 1), alignment: .trailing)
        .task { await vm.refreshAll(silent: true) }
        .sheet(item: $membersProject) { project in
            ProjectMembersView(project: project)
        }
        .sheet(isPresented: $showAccount) {
            AccountSheet(app: app)
                .presentationDetents([.medium, .large])
        }
        .alert(activeAlertTitle, isPresented: activeAlertPresented) {
            TextField(activeAlertPlaceholder, text: $alertText)
            Button(activeAlertConfirmTitle) { confirmAlert() }
            Button("Annuler", role: .cancel) { activeAlert = nil }
        } message: {
            if let message = activeAlertMessage {
                Text(message)
            }
        }
        .confirmationDialog(deleteTitle, isPresented: deletePresented, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { confirmDelete() }
            Button("Annuler", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(deleteMessage)
        }
    }

    // MARK: - En-tête du panneau

    private var topBar: some View {
        HStack(spacing: 8) {
            Text("Syntax")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(Term.text)
            Spacer()
            Button {
                Haptics.play(.navigation)
                vm.newChat()
                onClose()
            } label: {
                HStack(spacing: 5) {
                    Text("+").font(Term.mono(18)).foregroundColor(Term.text)
                        .font(.system(size: 11, weight: .semibold))
                    Text("Nouveau")
                        .font(Term.mono(11))
                }
                .foregroundColor(Term.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.accentSoft))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.accent.opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Nouvelle conversation")

            Button {
                Haptics.play(.navigation)
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Term.muted)
                    .squareChip(28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fermer le panneau")
        }
    }

    // MARK: - Vue générale (projets + conversations + corbeille)

    private var generalView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Term.muted)
                TextField("Rechercher…", text: $search)
                    .font(Term.mono(13))
                    .foregroundColor(Term.text)
                    .autocorrectionDisabled()
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Term.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Effacer la recherche")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.background))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))

            HStack(spacing: 8) {
                utilityButton(title: "Nouveau projet", icon: "folder.badge.plus") {
                    beginNewProject(for: nil)
                }
            }
            utilityButton(title: "Notes", icon: "note.text") {
                Haptics.play(.navigation)
                onNotes()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if vm.currentID == nil && vm.messages.isEmpty && !isSearching {
                        // Nouveau chat : il n'existe pas encore tant qu'aucun message n'est envoyé.
                        Button {
                            Haptics.play(.navigation)
                            onClose()
                        } label: {
                            HStack(spacing: 8) {
                                Text("+").font(Term.mono(18)).foregroundColor(Term.text)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Term.accent)
                                Text("Nouveau chat")
                                    .font(Term.mono(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(Term.accent)
                                Spacer(minLength: 4)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.accentSoft))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.accent.opacity(0.6), lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if isSearching {
                        sectionTitle("Résultats")
                        if searchResults.isEmpty {
                            emptyHint(icon: "magnifyingglass", text: "Aucune conversation trouvée.")
                        }
                        ForEach(searchResults) { c in
                            conversationRow(c, showProject: c.projectId != nil)
                        }
                        if !noteResults.isEmpty {
                            sectionTitle("Notes")
                            ForEach(noteResults.prefix(20)) { n in
                                searchHitRow(icon: "note.text", title: n.title.isEmpty ? "Sans titre" : n.title,
                                             subtitle: n.body) { onOpenNote(n.id) }
                            }
                        }
                        if !taskResults.isEmpty {
                            sectionTitle("Tâches")
                            ForEach(taskResults.prefix(20)) { t in
                                searchHitRow(icon: t.done ? "checkmark.circle.fill" : "circle", title: t.title,
                                             subtitle: nil) { onOpenTask(t.id) }
                            }
                        }
                        if !reminderResults.isEmpty {
                            sectionTitle("Rappels")
                            ForEach(reminderResults.prefix(20)) { r in
                                searchHitRow(icon: "bell", title: r.title,
                                             subtitle: r.date.formatted(date: .abbreviated, time: .shortened)) { onOpenReminder(r.id) }
                            }
                        }
                    } else {
                        if !vm.projects.isEmpty {
                            sectionTitle("Projets")
                            ForEach(vm.projects) { project in
                                projectRow(project)
                            }
                        }
                        sectionTitle("Conversations")
                        if looseConversations.isEmpty {
                            emptyHint(icon: "bubble.left.and.bubble.right",
                                      text: "Aucune conversation pour l'instant. Écris ou dicte ton premier message.")
                        }
                        ForEach(looseConversations) { c in
                            conversationRow(c, showProject: false)
                        }
                        trashCard
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }

    private func utilityButton(title: String, icon: String, accent: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(Term.mono(11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundColor(accent ? Term.accent : Term.text)
            .padding(.horizontal, 9)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent ? Term.accentSoft : Term.panelElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(accent ? Term.accent.opacity(0.35) : Term.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Bouton Corbeille : volontairement présenté comme une carte à part (rouge discret),
    /// différent du bouton Mémoire placé avec les actions du haut.
    private var trashCard: some View {
        Button {
            Haptics.play(.navigation)
            onTrash()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Term.danger.opacity(0.12)).frame(width: 32, height: 32)
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Term.danger)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Corbeille")
                        .font(Term.mono(13))
                        .foregroundColor(Term.text)
                    Text("Chats et projets · 30 jours")
                        .font(Term.mono(10))
                        .foregroundColor(Term.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Term.muted)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.danger.opacity(0.35), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 10)
    }

    private func searchHitRow(icon: String, title: String, subtitle: String?, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.play(.navigation)
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Term.accent)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Term.mono(13)).foregroundColor(Term.text).lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(Term.mono(11)).foregroundColor(Term.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panel))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(Term.mono(10))
            .foregroundColor(Term.muted)
            .padding(.top, 6)
            .padding(.horizontal, 4)
    }

    private func emptyHint(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(Term.muted)
            Text(text)
                .font(Term.mono(11))
                .foregroundColor(Term.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated.opacity(0.55)))
    }

    // MARK: - Lignes projets et conversations

    private func projectRow(_ project: ServerProject) -> some View {
        let count = vm.conversationCount(in: project)
        return Button {
            Haptics.play(.navigation)
            withAnimation(.easeOut(duration: 0.2)) { openedProjectID = project.id }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Term.accent)
                Text(project.name)
                    .font(Term.mono(13))
                    .fontWeight(.semibold)
                    .foregroundColor(Term.text)
                    .lineLimit(1)
                if let role = project.role, role != "owner" {
                    Text(role == "reader" ? "lecture" : "éditeur")
                        .font(Term.mono(9))
                        .foregroundColor(Term.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .overlay(Capsule().stroke(Term.border, lineWidth: 1))
                } else if project.shared == true {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 9))
                        .foregroundColor(Term.muted)
                }
                Spacer(minLength: 4)
                Text("\(count)")
                    .font(Term.mono(10))
                    .foregroundColor(Term.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Term.panel))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Term.muted)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                membersProject = project
            } label: {
                Label("Membres", systemImage: "person.2")
            }
            if project.role == nil || project.role == "owner" {
                Button {
                    beginRenameProject(project)
                } label: {
                    Label("Renommer", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    Haptics.play(.warning)
                    deleteTarget = .project(project)
                } label: {
                    Label("Supprimer", systemImage: "trash")
                }
            }
        }
    }

    private func conversationRow(_ c: ServerConversation, showProject: Bool) -> some View {
        let isCurrent = c.id == vm.currentID
        let writing = vm.isWriting(in: c.id)
        let pending = vm.hasPendingQueue(in: c.id)
        return Button {
            openConversation(c)
        } label: {
            HStack(spacing: 7) {
                if c.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Term.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title)
                        .font(Term.mono(13))
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundColor(isCurrent ? Term.accent : Term.text)
                        .lineLimit(1)
                    if showProject, let projectName = vm.projectName(c.projectId) {
                        Label(projectName, systemImage: "folder")
                            .font(Term.mono(10))
                            .foregroundColor(Term.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if writing {
                    TerminalSpinner()
                        .accessibilityLabel("Réponse en cours")
                } else if pending {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Term.accent)
                        .accessibilityLabel("Message en attente")
                }
                if c.locked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Term.muted)
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isCurrent ? Term.accentSoft : Term.panelElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isCurrent ? Term.accent.opacity(0.85) : Term.border, lineWidth: isCurrent ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            conversationMenu(c)
        }
    }

    /// Menu d'appui long sur une conversation : toutes les actions avec icônes.
    @ViewBuilder
    private func conversationMenu(_ c: ServerConversation) -> some View {
        Button {
            Task { await vm.togglePin(c) }
        } label: {
            Label(c.pinned ? "Désépingler" : "Épingler",
                  systemImage: c.pinned ? "pin.slash" : "pin")
        }
        Button {
            toggleLock(c)
        } label: {
            Label(c.locked ? "Déverrouiller la conversation" : "Verrouiller la conversation",
                  systemImage: c.locked ? "lock.open" : "lock")
        }
        Button {
            beginRenameConversation(c)
        } label: {
            Label("Renommer", systemImage: "pencil")
        }
        Menu {
            let targets = vm.projects.filter { $0.id != c.projectId }
            if targets.isEmpty && c.projectId == nil {
                Text("Aucun projet disponible")
            }
            ForEach(targets) { project in
                Button {
                    Task { await vm.moveConversation(c, to: project) }
                } label: {
                    Label(project.name, systemImage: "folder")
                }
            }
            if c.projectId != nil {
                Divider()
                Button {
                    Task { await vm.moveConversation(c, to: nil) }
                } label: {
                    Label("Retirer du projet", systemImage: "folder.badge.minus")
                }
            }
            Divider()
            Button {
                beginNewProject(for: c)
            } label: {
                Label("Nouveau projet…", systemImage: "folder.badge.plus")
            }
        } label: {
            Label("Ajouter à un projet", systemImage: "folder.badge.plus")
        }
        Divider()
        Button(role: .destructive) {
            Haptics.play(.warning)
            deleteTarget = .conversation(c)
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
    }

    // MARK: - Vue d'un projet

    private func projectView(_ project: ServerProject) -> some View {
        let items = ordered(vm.conversations.filter { $0.projectId == project.id })
        let canManage = project.role == nil || project.role == "owner"
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Button {
                    Haptics.play(.navigation)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { openedProjectID = nil }
                } label: {
                    Label("Projets", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Term.accent)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                Menu {
                    Button { membersProject = project } label: { Label("Gérer les membres", systemImage: "person.2") }
                    if canManage {
                        Button { beginRenameProject(project) } label: { Label("Renommer", systemImage: "pencil") }
                        Divider()
                        Button(role: .destructive) {
                            Haptics.play(.warning)
                            deleteTarget = .project(project)
                        } label: { Label("Supprimer le projet", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Term.muted)
                        .frame(width: 34, height: 30)
                        .background(Term.panelElevated, in: Capsule())
                }
                .accessibilityLabel("Options du projet")
            }

            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(Term.accent)
                    .frame(width: 48, height: 48)
                    .background(Term.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(Term.text)
                        .lineLimit(2)
                    HStack(spacing: 7) {
                        Text("\(items.count) conversation\(items.count > 1 ? "s" : "")")
                        if let role = project.role, role != "owner" {
                            Text("·")
                            Text(role == "reader" ? "Accès lecteur" : "Accès éditeur")
                        } else if project.shared == true {
                            Text("·")
                            Text("Projet partagé")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundColor(Term.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Term.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))

            Button {
                Haptics.play(.navigation)
                vm.newChat(projectID: project.id)
                onClose()
            } label: {
                Label("Nouvelle conversation", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Term.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Term.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 25, weight: .light))
                                .foregroundColor(Term.muted)
                            Text("Ce projet est encore vide")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Term.text)
                            Text("Crée une conversation pour commencer à organiser ton travail ici.")
                                .font(.system(size: 12))
                                .foregroundColor(Term.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                        .padding(.horizontal, 12)
                        .background(Term.panel.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Text("RÉCENTES")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(1.1)
                            .foregroundColor(Term.muted)
                            .padding(.horizontal, 4)
                            .padding(.top, 3)
                        ForEach(items) { c in conversationRow(c, showProject: false) }
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: items.count)
    }

    // MARK: - Compte + réglages en bas

    private var accountBottomRow: some View {
        let isUser = app.phase == .user
        let name = isUser ? (app.me?.username ?? "Mon compte") : "Invité"
        let subtitle: String = {
            if isUser, let me = app.me {
                return (me.isAdmin == true ? "ADMIN · " : "") + "\(me.label) · \(me.quota.displayText) tokens"
            }
            return isUser ? "Compte" : "Espace invité"
        }()
        return HStack(spacing: 10) {
            Button {
                Haptics.play(.navigation)
                showAccount = true
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Term.accentSoft).frame(width: 34, height: 34)
                        if isUser {
                            Text(String(name.prefix(1)).uppercased())
                                .font(Term.mono(14))
                                .fontWeight(.bold)
                                .foregroundColor(Term.accent)
                        } else {
                            Image(systemName: "person.fill")
                                .font(.system(size: 13))
                                .foregroundColor(Term.accent)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(Term.mono(13))
                            .fontWeight(.semibold)
                            .foregroundColor(Term.text)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(Term.mono(10))
                            .foregroundColor(Term.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Compte")

            Button {
                Haptics.play(.navigation)
                onSettings()
            } label: {
                Text("⚙").font(Term.mono(16)).foregroundColor(Term.text)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Term.text)
                    .squareChip(36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Réglages")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
    }

    // MARK: - Actions conversations / projets

    private func openConversation(_ c: ServerConversation) {
        guard c.id != vm.currentID else {
            onClose()
            return
        }
        if c.locked {
            Haptics.play(.navigation)
            Task {
                let ok = await ChatLock.authenticate()
                guard ok else {
                    Haptics.play(.warning)
                    ToastCenter.shared.show(.error, "Déverrouillage annulé")
                    return
                }
                Haptics.play(.success)
                await vm.open(c)
                onClose()
            }
        } else {
            Haptics.play(.navigation)
            Task {
                await vm.open(c)
                onClose()
            }
        }
    }

    private func toggleLock(_ c: ServerConversation) {
        if c.locked {
            Task {
                let ok = await ChatLock.authenticate()
                guard ok else {
                    Haptics.play(.warning)
                    ToastCenter.shared.show(.error, "Déverrouillage annulé")
                    return
                }
                Haptics.play(.success)
                await vm.setLocked(c, locked: false)
            }
        } else {
            Haptics.play(.importantAction)
            Task { await vm.setLocked(c, locked: true) }
        }
    }

    private func beginNewProject(for conversation: ServerConversation?) {
        Haptics.play(.navigation)
        alertText = ""
        activeAlert = .newProject(conversation)
    }

    private func beginRenameConversation(_ c: ServerConversation) {
        Haptics.play(.navigation)
        alertText = c.title
        activeAlert = .renameConversation(c)
    }

    private func beginRenameProject(_ project: ServerProject) {
        Haptics.play(.navigation)
        alertText = project.name
        activeAlert = .renameProject(project)
    }

    // MARK: - Alertes

    private var activeAlertPresented: Binding<Bool> {
        Binding(
            get: { activeAlert != nil },
            set: { if !$0 { activeAlert = nil } }
        )
    }

    private var activeAlertTitle: String {
        guard let alert = activeAlert else { return "" }
        switch alert {
        case .newProject: return "Nouveau projet"
        case .renameConversation: return "Renommer la conversation"
        case .renameProject: return "Renommer le projet"
        }
    }

    private var activeAlertPlaceholder: String {
        guard let alert = activeAlert else { return "" }
        switch alert {
        case .newProject: return "Nom du projet"
        case .renameConversation: return "Titre de la conversation"
        case .renameProject: return "Nom du projet"
        }
    }

    private var activeAlertConfirmTitle: String {
        guard let alert = activeAlert else { return "" }
        switch alert {
        case .newProject: return "Créer"
        case .renameConversation, .renameProject: return "Enregistrer"
        }
    }

    private var activeAlertMessage: String? {
        guard let alert = activeAlert else { return nil }
        switch alert {
        case .newProject(let c):
            return c == nil ? "Le projet sera créé et vide." : "La conversation sera ajoutée à ce nouveau projet."
        case .renameConversation, .renameProject:
            return nil
        }
    }

    private func confirmAlert() {
        guard let alert = activeAlert else { return }
        let text = alertText.trimmingCharacters(in: .whitespacesAndNewlines)
        activeAlert = nil
        guard !text.isEmpty else { return }
        Haptics.play(.success)
        switch alert {
        case .newProject(let c):
            Task {
                if let project = await vm.createProject(name: text), let c {
                    await vm.moveConversation(c, to: project)
                }
            }
        case .renameConversation(let c):
            Task { await vm.rename(c, to: text) }
        case .renameProject(let p):
            Task { await vm.renameProject(p, to: text) }
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )
    }

    private var deleteTitle: String {
        guard let target = deleteTarget else { return "" }
        switch target {
        case .conversation: return "Supprimer cette conversation ?"
        case .project: return "Supprimer ce projet ?"
        }
    }

    private var deleteMessage: String {
        guard let target = deleteTarget else { return "" }
        switch target {
        case .conversation:
            return "Elle sera placée dans la corbeille pendant 30 jours."
        case .project:
            return "Le projet ira dans la corbeille pendant 30 jours. Ses conversations reviennent dans la liste principale."
        }
    }

    private func confirmDelete() {
        guard let target = deleteTarget else { return }
        deleteTarget = nil
        Haptics.play(.warning)
        switch target {
        case .conversation(let c):
            Task { await vm.delete(c) }
        case .project(let p):
            if openedProjectID == p.id {
                withAnimation(.easeOut(duration: 0.2)) { openedProjectID = nil }
            }
            Task { await vm.deleteProject(p) }
        }
    }
}

/// Fiche compte ouverte depuis le bas du panneau : profil, offre, quota, déconnexion.
private struct AccountSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Label("$ compte", systemImage: "person.crop.circle.fill")
                            .font(Term.mono(18))
                            .foregroundColor(Term.accent)
                        Spacer()
                        Button("OK") {
                            Haptics.play(.navigation)
                            dismiss()
                        }
                        .font(Term.mono(15))
                        .foregroundColor(Term.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Term.accentSoft)
                        .clipShape(Capsule())
                    }

                    if app.phase == .user, let me = app.me {
                        VStack(spacing: 0) {
                            infoRow("pseudo", me.username ?? "-")
                            divider
                            infoRow("offre", me.label)
                            if me.isAdmin == true {
                                divider
                                infoRow("statut", "ADMIN · quotas illimités")
                            }
                            divider
                            infoRow("tokens restants aujourd'hui", me.quota.displayText)
                        }
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))

                        Button {
                            Haptics.play(.warning)
                            Task {
                                await app.logout()
                                dismiss()
                            }
                        } label: {
                            Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                                .font(Term.mono(14))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.danger.opacity(0.08)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.danger.opacity(0.25), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Mode invité", systemImage: "person.fill")
                                .font(Term.mono(15))
                                .foregroundColor(Term.text)
                            Text("Tes conversations, projets et notes sont conservés sur le serveur dans un espace lié à cet appareil. Crée un compte pour les retrouver avec ton pseudo.")
                                .font(Term.mono(12))
                                .foregroundColor(Term.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))

                        Button {
                            Haptics.play(.navigation)
                            Task {
                                await app.logout()
                                dismiss()
                            }
                        } label: {
                            Label("Se connecter / créer un compte", systemImage: "person.crop.circle.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AccentButtonStyle())
                    }
                }
                .padding(18)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Term.border).frame(height: 1)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(Term.mono(12))
                .foregroundColor(Term.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(Term.mono(13))
                .foregroundColor(Term.text)
                .multilineTextAlignment(.trailing)
        }
        .padding(14)
    }
}
