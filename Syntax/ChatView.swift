import SwiftUI
import UIKit
import PhotosUI

/// Distance entre le bas du contenu de la conversation et le bas de la zone visible.
/// Sert à savoir si l'utilisateur est resté en bas (suivi automatique du streaming)
/// ou s'il est remonté lire l'historique (aucune téléportation).
private struct ScrollBottomDistanceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Écran principal : en-tête avec le nom de la conversation, messages, file d'attente,
/// lecture vocale, saisie et dictée avec forme d'onde (comme l'ancienne version).
struct MainView: View {
    @ObservedObject var app: AppModel
    @StateObject private var vm = ChatViewModel()
    @StateObject private var speech = SpeechOutput()
    @ObservedObject private var dictation = SpeechService.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSizeRaw = TextSizeOption.system.rawValue

    @State private var showDrawer = false
    @State private var showSettings = false
    @State private var showPDFShare = false
    @State private var pdfURL: URL?
    @State private var showNotes = false
    @State private var noteFocusID: String?
    @State private var showTasks = false
    @State private var taskFocusID: String?
    @State private var showReminders = false
    @State private var reminderFocusID: String?
    @State private var showTrash = false
    @State private var showSearch = false
    @State private var showFilePicker = false
    @State private var showPhotoPicker = false
    @State private var viewerFile: PendingFile?
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var searchTarget: UUID?
    /// Incrémenté sur une action volontaire (envoi, modification, réessai) : recolle en bas
    /// même si l'utilisateur lisait l'historique. Les mises à jour du streaming, elles,
    /// ne forcent jamais le défilement.
    @State private var scrollRequest = 0
    /// L'utilisateur est resté en bas : les nouveaux mots suivent. Dès qu'il remonte
    /// dans l'historique, le suivi s'arrête (aucune téléportation) jusqu'à son retour en bas.
    @State private var stickToBottom = true

    @State private var editingMessageID: UUID?
    @State private var editText = ""
    @State private var dictationBase = ""
    @FocusState private var inputFocused: Bool

    @State private var textPrompt: TextPrompt?
    @State private var promptText = ""
    @State private var showDeleteConfirm = false

    private enum TextPrompt: Equatable, Identifiable {
        case rename, newProject
        var id: String {
            switch self {
            case .rename: return "rename"
            case .newProject: return "newProject"
            }
        }
    }

    private var aiFont: AIFont { AIFont(rawValue: aiFontRaw) ?? .nunito }
    private var textSize: TextSizeOption { TextSizeOption(rawValue: textSizeRaw) ?? .system }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                messagesList
                if !vm.queue.isEmpty { queueBar }
                if speech.speakingID != nil { speakBar }
                if let err = vm.errorText { errorBar(err) }
                inputBar
            }
            // Le chat est poussé vers la droite par le panneau latéral (il ne passe plus dessous).
            .offset(x: showDrawer ? 312 : 0)

            if showDrawer {
                // Zone transparente au-dessus du chat : un toucher en dehors du panneau le ferme.
                // (Color.clear ne reçoit aucun toucher sans contentShape.)
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .zIndex(1)
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = false }
                    }
                SidebarView(
                    vm: vm,
                    app: app,
                    onClose: {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = false }
                    },
                    onSettings: {
                        showSettings = true
                    },
                    onTrash: {
                        showTrash = true
                    },
                    onNotes: {
                        noteFocusID = nil
                        showNotes = true
                    },
                    onOpenNote: { id in
                        noteFocusID = id
                        showNotes = true
                    },
                    onOpenTask: { id in
                        taskFocusID = id
                        showTasks = true
                    },
                    onOpenReminder: { id in
                        reminderFocusID = id
                        showReminders = true
                    },
                )
                .frame(width: 312)
                .transition(.move(edge: .leading))
                .zIndex(2)
            }
            if showSearch {
                ChatSearchPanel(
                    messages: vm.messages,
                    onPick: { id in
                        showSearch = false
                        searchTarget = nil
                        DispatchQueue.main.async { searchTarget = id }
                    },
                    onClose: { showSearch = false }
                )
                .zIndex(3)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.88), value: showDrawer)
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { v in
                    // Ouverture : seulement depuis le bord gauche de l'écran (comme le geste retour d'iOS),
                    // pour ne pas l'activer par accident pendant la lecture, le défilement ou la sélection.
                    let fromLeftEdge = v.startLocation.x < 24
                    if !showDrawer && fromLeftEdge && v.translation.width > 90 && abs(v.translation.height) < 70 {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = true }
                    }
                    // Panneau ouvert : un glissement vers la gauche le referme.
                    if showDrawer && v.translation.width < -60 && abs(v.translation.height) < 70 {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = false }
                    }
                }
        )
        .task {
            await vm.refreshAll(silent: false)
            await vm.restoreLastChatIfNeeded()
            // Le retour réseau relance la file d'attente une seule fois, pas en boucle aveugle.
            NetworkMonitor.shared.onReconnect { [weak vm] in
                vm?.resumePendingQueues()
            }
            // Actualisation silencieuse en arrière-plan uniquement (plus de retente hors-ligne ici :
            // c'est NetworkMonitor qui relance la file, sur un vrai changement de connectivité).
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { break }
                // On lit l'état réel de l'app (la valeur capturée de scenePhase peut être ancienne).
                if UIApplication.shared.applicationState == .active && NetworkMonitor.shared.isOnline {
                    await vm.refreshAll(silent: true)
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                // Raccourci Siri « Nouvelle conversation » : ouvre un chat vide.
                if UserDefaults.standard.bool(forKey: "pendingNewChat") {
                    UserDefaults.standard.set(false, forKey: "pendingNewChat")
                    editingMessageID = nil
                    vm.newChat()
                }
                if NetworkMonitor.shared.isOnline { vm.resumePendingQueues() }
                Task {
                    await vm.refreshAll(silent: true)
                    await vm.resumeIfRunning()
                }
            } else if phase == .background {
                dictation.stop()
                speech.stop()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .syntaxInteractiveSubmit)) { notification in
            guard let response = notification.object as? String, !response.isEmpty else { return }
            vm.input = response
            sendCurrent()
        }
        .onChange(of: vm.currentSessionToken) { _ in
            // Changement de conversation : on abandonne une éventuelle modification en cours.
            editingMessageID = nil
            editText = ""
        }
        .onDisappear {
            dictation.stop()
            speech.stop()
        }
        .onChange(of: dictation.transcript) { value in
            // Le texte dicté remplace la partie en cours, sans dupliquer ce qui était déjà écrit.
            guard dictation.isRecording else { return }
            vm.input = composedDictation(value)
        }
        .alert(promptTitle, isPresented: promptPresented) {
            TextField(promptPlaceholder, text: $promptText)
            Button(promptConfirmTitle) { confirmTextPrompt() }
            Button("Annuler", role: .cancel) { textPrompt = nil }
        } message: {
            Text(promptMessage)
        }
        .confirmationDialog("Supprimer cette conversation ?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                Haptics.play(.warning)
                Task { await vm.deleteCurrent() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Elle sera placée dans la corbeille pendant 30 jours.")
        }
        .sheet(isPresented: $showPDFShare) {
            ShareSheet(items: pdfURL.map { [$0] } ?? [])
        }
        .sheet(isPresented: $showSettings) { SettingsView(app: app) }
        .onAppear { SyntaxNotifier.shared.setup() }
        .onReceive(SyntaxNotifier.shared.$pendingConversationID) { pendingID in
            handlePendingConversation(pendingID)
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: Attachments.types, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { vm.addFiles(urls) }
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $photoSelection,
            maxSelectionCount: Attachments.maxFiles,
            matching: .any(of: [.images, .videos])
        )
        .fullScreenCover(item: $viewerFile) { file in
            MediaViewer(file: file)
        }
        .onChange(of: photoSelection) { items in
            guard !items.isEmpty else { return }
            photoSelection = []
            Task { await vm.addMedia(items) }
        }
        .sheet(isPresented: $showNotes) { NotesView(focusID: noteFocusID) }
        .sheet(isPresented: $showTasks) { ToDoView(focusID: taskFocusID) }
        .sheet(isPresented: $showReminders) { RemindersView(focusID: reminderFocusID) }
        .sheet(isPresented: $showTrash) { TrashView(vm: vm) }
    }

    private func handlePendingConversation(_ id: String?) {
        guard let id else { return }
        SyntaxNotifier.shared.pendingConversationID = nil
        if let conversation = vm.conversations.first(where: { $0.id == id }) {
            Task { await vm.open(conversation) }
        }
    }

    // MARK: - Invite de texte (renommer / nouveau projet)

    private var promptPresented: Binding<Bool> {
        Binding(
            get: { textPrompt != nil },
            set: { if !$0 { textPrompt = nil } }
        )
    }

    private var promptTitle: String {
        textPrompt == .newProject ? "Nouveau projet" : "Renommer la conversation"
    }

    private var promptPlaceholder: String {
        textPrompt == .newProject ? "Nom du projet" : "Titre de la conversation"
    }

    private var promptConfirmTitle: String {
        textPrompt == .newProject ? "Créer et ajouter" : "Enregistrer"
    }

    private var promptMessage: String {
        textPrompt == .newProject ? "Le chat courant sera rangé dans ce projet." : "Choisis un titre court pour retrouver cette conversation."
    }

    private func confirmTextPrompt() {
        guard let prompt = textPrompt else { return }
        let value = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        textPrompt = nil
        guard !value.isEmpty else { return }
        Haptics.play(.navigation)
        switch prompt {
        case .rename:
            Task { await vm.renameCurrent(to: value) }
        case .newProject:
            Task { await vm.createProjectAndAddCurrent(name: value) }
        }
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                inputFocused = false
                dismissKeyboard()
                withAnimation(.easeOut(duration: 0.2)) { showDrawer.toggle() }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(Term.text)
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Ouvrir le panneau des conversations")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(vm.displayTitle)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(Term.text)
                        .lineLimit(1)
                    if vm.currentIsLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Term.accent)
                    }
                    if vm.currentIsPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Term.accent)
                    }
                }
                if let projectName = vm.projectName(vm.currentProjectID) {
                    Text(projectName)
                        .font(Term.mono(10))
                        .foregroundColor(Term.accent)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                editingMessageID = nil
                editText = ""
                vm.input = ""
                inputFocused = false
                Haptics.play(.navigation)
                vm.newChat()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Term.accent)
                    .headerIconChip()
            }
            .accessibilityLabel("Nouvelle conversation")

            // Menu « … » toujours cliquable, même pendant une génération ou sur un brouillon.
            Menu {
                headerMenu
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(Term.accent)
                    .headerIconChip()
            }
            .accessibilityLabel("Options de la conversation")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .background(Term.panel.opacity(0.88).ignoresSafeArea(.container, edges: .top))
        .overlay(Rectangle().fill(Term.border.opacity(0.65)).frame(height: 0.5), alignment: .bottom)
    }

    @ViewBuilder
    private var headerMenu: some View {
        Button {
            showSearch = true
        } label: {
            Label("Rechercher dans le chat", systemImage: "magnifyingglass")
        }
        .disabled(vm.messages.isEmpty)
        Button {
            Task { await vm.togglePinCurrent() }
        } label: {
            Label(vm.currentIsPinned ? "Désépingler" : "Épingler",
                  systemImage: vm.currentIsPinned ? "pin.slash" : "pin")
        }
        .disabled(!vm.canManageCurrent)
        Button {
            Task { await vm.toggleLockCurrent() }
        } label: {
            Label(vm.currentIsLocked ? "Déverrouiller le chat" : "Verrouiller le chat",
                  systemImage: vm.currentIsLocked ? "lock.open" : "lock")
        }
        .disabled(!vm.canManageCurrent)
        Button {
            promptText = vm.displayTitle
            textPrompt = .rename
        } label: {
            Label("Renommer", systemImage: "pencil")
        }
        .disabled(!vm.canManageCurrent)
        Menu {
            if vm.projects.isEmpty {
                Text("Aucun projet disponible")
            }
            ForEach(vm.projects) { project in
                Button {
                    Task { await vm.setCurrentProject(project.id) }
                } label: {
                    Label(project.name, systemImage: vm.currentProjectID == project.id ? "checkmark.circle.fill" : "folder")
                }
            }
            if vm.currentProjectID != nil {
                Divider()
                Button {
                    Task { await vm.setCurrentProject(nil) }
                } label: {
                    Label("Retirer du projet", systemImage: "folder.badge.minus")
                }
            }
            Divider()
            Button {
                promptText = ""
                textPrompt = .newProject
            } label: {
                Label("Nouveau projet…", systemImage: "folder.badge.plus")
            }
        } label: {
            Label("Ajouter à un projet", systemImage: "folder.badge.plus")
        }
        .disabled(!vm.canManageCurrent)
        Divider()
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
        .disabled(vm.currentID == nil)
        Divider()
        Button {
            showSettings = true
        } label: {
            Label("Réglages", systemImage: "gearshape")
        }
    }

    // MARK: - Messages

    private var messagesList: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if vm.messages.isEmpty {
                            emptyState
                                .id("emptyState-\(vm.currentID ?? "draft")")
                        }
                        ForEach(vm.messages) { msg in
                            MessageView(
                                message: msg,
                                aiFont: aiFont,
                                scale: textSize.scale,
                                showCursor: vm.isWriting && msg.id == vm.streamingID && msg.role == "assistant",
                                speaking: speech.speakingID == msg.id,
                                busy: vm.isWriting,
                                isEditing: editingMessageID == msg.id,
                                onCopy: { copyMessage(msg.text) },
                                onEdit: { startEditing(msg) },
                                onRetry: {
                                    Haptics.play(.navigation)
                                    scrollRequest += 1
                                    Task { await vm.retry(messageID: msg.id) }
                                },
                                onSpeak: { toggleSpeak(msg) },
                                onToggleActivity: { aid in toggleActivity(msg.id, aid: aid) }
                            )
                            .id(msg.id)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    // Distance entre le bas du contenu et le bas de l'écran : négative ou
                    // nulle quand on est en bas, positive quand on a remonté l'historique.
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: ScrollBottomDistanceKey.self,
                                value: geo.frame(in: .named("messagesScroll")).maxY - outer.size.height
                            )
                        }
                    )
                }
                .coordinateSpace(name: "messagesScroll")
                .scrollDismissesKeyboard(.interactively)
                // Geste de l'utilisateur vers le bas (il remonte l'historique) : on arrête
                // de suivre la génération, les mots suivants ne le ramènent pas en bas.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            if value.translation.height > 8 && stickToBottom { stickToBottom = false }
                        }
                )
                .onPreferenceChange(ScrollBottomDistanceKey.self) { distance in
                    // Retour en bas : le suivi reprend.
                    if distance < 40 && !stickToBottom { stickToBottom = true }
                }
                .onTapGesture { dismissKeyboard() }
                .onChange(of: vm.messages.last?.text) { _ in scrollToBottom(proxy) }
                .onChange(of: vm.messages.last?.reasoning) { _ in scrollToBottom(proxy) }
                .onChange(of: streamingText) { _ in scrollToBottom(proxy) }
                .onChange(of: streamingReasoning) { _ in scrollToBottom(proxy) }
                .onChange(of: streamingActivitiesSignature) { _ in scrollToBottom(proxy) }
                .onChange(of: vm.streamingID) { _ in scrollToBottom(proxy) }
                .onChange(of: vm.messages.count) { _ in scrollToBottom(proxy) }
                .onChange(of: scrollRequest) { _ in scrollToBottom(proxy, force: true) }
                .onChange(of: vm.currentID) { _ in
                    // Nouvelle session (ex. après suppression) : on revient en haut
                    // au lieu de garder la position de scroll de l'ancienne conversation.
                    if vm.messages.isEmpty {
                        withAnimation(nil) {
                            proxy.scrollTo("emptyState-\(vm.currentID ?? "draft")", anchor: .top)
                        }
                    }
                }
                .onChange(of: vm.currentSessionToken) { _ in scrollToBottom(proxy, force: true) }
                .onChange(of: searchTarget) { id in
                    if let id { withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) } }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !stickToBottom && !vm.messages.isEmpty {
                        Button {
                            Haptics.play(.navigation)
                            stickToBottom = true
                            scrollToBottom(proxy, force: true)
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Term.text)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Term.panel))
                                .overlay(Circle().strokeBorder(Term.border, lineWidth: 1))
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        .accessibilityLabel("Descendre en bas")
                    }
                }
                .animation(Motion.crisp, value: stickToBottom)
            }
        }
    }

    private var streamingText: String? {
        guard let id = vm.streamingID else { return nil }
        return vm.messages.first { $0.id == id }?.text
    }

    private var streamingReasoning: String? {
        guard let id = vm.streamingID else { return nil }
        return vm.messages.first { $0.id == id }?.reasoning
    }

    /// Signature des activités du message en cours (réflexion, outils, sous-étapes) :
    /// change à chaque ligne ajoutée, terminée, dépliée ou complétée.
    private var streamingActivitiesSignature: String {
        guard let id = vm.streamingID,
              let msg = vm.messages.first(where: { $0.id == id }) else { return "" }
        return msg.activities.map { a in
            "\(a.id):\(a.running ? 1 : 0):\(a.expanded ? 1 : 0):\(a.sublines.count):\(a.text.count):\(a.args.count):\(a.result.count)"
        }.joined(separator: "|")
    }

    /// Fait défiler vers la réponse en cours de streaming si elle existe (même
    /// lorsqu'un message mis en file d'attente la suit), sinon vers le dernier message.
    /// `force` sert aux actions volontaires (envoi, changement de chat) : on recolle en bas.
    /// Pendant le streaming, on ne bouge plus si l'utilisateur lit l'historique.
    private func scrollToBottom(_ proxy: ScrollViewProxy, force: Bool = false) {
        guard force || stickToBottom else { return }
        if force { stickToBottom = true }
        guard let id = vm.streamingID ?? vm.messages.last?.id else { return }
        proxy.scrollTo(id, anchor: .bottom)
    }

    private var welcomeGreeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let pool: [String]
        if hour < 12 {
            pool = [
                "On travaille sur quoi ce matin ?",
                "Prêt à bien commencer ?",
                "Une idée pour lancer la journée ?",
                "Comment puis-je t'aider ?",
            ]
        } else if hour < 18 {
            pool = [
                "On travaille sur quoi ?",
                "Une idée en tête ?",
                "Qu'est-ce qu'on explore ?",
                "Comment puis-je t'aider ?",
            ]
        } else {
            pool = [
                "On avance sur quoi ce soir ?",
                "Un dernier point ensemble ?",
                "Une idée avant de finir la journée ?",
                "Comment puis-je t'aider ?",
            ]
        }
        let seed = abs((vm.currentID ?? "draft").hashValue &+ Calendar.current.component(.day, from: Date()))
        return pool[seed % pool.count]
    }

    private var emptyState: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                Image("SyntaxLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Term.border, lineWidth: 1)
                    )
                    .accessibilityHidden(true)

                Text(welcomeGreeting)
                    .font(Term.display(28))
                    .foregroundStyle(Term.text)
                    .multilineTextAlignment(.center)

                Text("Pose une question, explore une idée ou confie-moi une tâche.")
                    .font(.subheadline)
                    .foregroundStyle(Term.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(.top, 12)

            VStack(spacing: 10) {
                ForEach(Array(vm.starters.prefix(3).enumerated()), id: \.offset) { index, starter in
                    Button {
                        Haptics.play(.navigation)
                        vm.input = starter
                        vm.send()
                        scrollRequest += 1
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: starterSymbol(index))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Term.accent)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Term.accentSoft))

                            Text(starter)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(Term.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Term.muted)
                        }
                        .padding(.horizontal, 14)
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
                    .buttonStyle(SyntaxStarterButtonStyle())
                }
            }
            if let projectName = vm.projectName(vm.currentProjectID) {
                Label("Nouveau chat dans « \(projectName) »", systemImage: "folder.fill")
                    .font(Term.mono(11))
                    .foregroundColor(Term.accent)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Term.accentSoft))
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.top, 38)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func starterSymbol(_ index: Int) -> String {
        ["sparkles", "magnifyingglass", "lightbulb", "terminal", "chart.bar", "pencil.line"][index % 6]
    }


    private func toggleActivity(_ messageID: UUID, aid: String) {
        vm.toggleActivity(messageID, activityID: aid)
        Haptics.play(.navigation)
    }

    private func copyMessage(_ text: String) {
        UIPasteboard.general.string = text
        ToastCenter.shared.show(.success, "Copié")
        Haptics.play(.success)
    }

    private func startEditing(_ message: Message) {
        // Modifier un message reste possible même pendant une génération :
        // l'envoi arrêtera proprement la génération en cours avant de renvoyer.
        guard message.role == "user" else { return }
        if dictation.isRecording { dictation.stop() }
        editingMessageID = message.id
        vm.input = Attachments.parse(message.text).body
        inputFocused = true
        Haptics.play(.navigation)
    }

    private func toggleSpeak(_ message: Message) {
        guard !message.text.isEmpty else { return }
        if speech.speakingID == message.id {
            speech.stop()
        } else {
            speech.speak(message.text, id: message.id)
            Haptics.play(.navigation)
        }
    }

    // MARK: - File d'attente

    private var queueBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Term.accent)
            Text("\(vm.queue.count) message\(vm.queue.count > 1 ? "s" : "") en attente")
                .font(Term.mono(12))
                .foregroundColor(Term.accent)
            Spacer()
            Button("Réessayer") {
                Haptics.play(.navigation)
                Task { await vm.drain(force: true) }
            }
            .font(Term.mono(12))
            .foregroundColor(vm.isWriting ? Term.muted : Term.text)
            .disabled(vm.isWriting)
            Button("Effacer") {
                Haptics.play(.warning)
                vm.clearQueue()
            }
            .font(Term.mono(12))
            .foregroundColor(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.panelElevated)
    }

    // MARK: - Lecture vocale

    private var speakBar: some View {
        HStack(spacing: 18) {
            HStack(spacing: 7) {
                Image(systemName: speech.paused ? "pause.circle.fill" : "speaker.wave.2.fill")
                    .foregroundColor(Term.accent)
                Text(speech.paused ? "Lecture en pause" : "Lecture à voix haute…")
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
            }
            Spacer()
            Button { speech.togglePause() } label: {
                Image(systemName: speech.paused ? "play.fill" : "pause.fill")
                    .foregroundColor(Term.accent)
                    .squareChip(28)
            }
            Button { speech.stop() } label: {
                Image(systemName: "stop.fill")
                    .foregroundColor(Term.text)
                    .squareChip(28)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Term.panel)
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .top)
    }

    // MARK: - Erreur

    private func errorBar(_ err: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(Term.danger)
            Text(err)
                .font(Term.mono(12))
                .foregroundColor(Term.danger)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if vm.queue.isEmpty && !vm.isWriting && !vm.messages.isEmpty {
                Button("Réessayer") {
                    Haptics.play(.navigation)
                    Task { await vm.retryLast() }
                }
                .font(Term.mono(12))
                .foregroundColor(Term.accent)
            }
            Button {
                vm.errorText = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Term.muted)
                    .squareChip(26)
            }
            .accessibilityLabel("Masquer l'erreur")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.danger.opacity(0.08))
        .overlay(Rectangle().fill(Term.danger.opacity(0.25)).frame(height: 1), alignment: .top)
    }

    // MARK: - Saisie et dictée

    private var inputBar: some View {
        let scale = textSize.scale
        return VStack(spacing: 6) {
            if let err = dictation.errorText {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(err)
                        .font(Term.mono(11))
                    Spacer()
                }
                .foregroundColor(.orange)
                .padding(.horizontal, 4)
            }
            if editingMessageID != nil {
                editHintBar(scale)
            }
            normalInputBar(scale)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .background(Term.panel.opacity(0.94).ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Term.border.opacity(0.65)).frame(height: 0.5), alignment: .top)
    }

    /// Fichiers prêts à être joints : nom et croix pour les retirer.
    private var pendingFilesBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(vm.pendingFiles) { f in
                    if f.thumbnail != nil {
                        mediaTile(f)
                    } else {
                    HStack(spacing: 5) {
                        if let thumb = f.thumbnail {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 26, height: 26)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(alignment: .bottomTrailing) {
                                    if f.kind == .video {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 7, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(2)
                                    }
                                }
                        } else {
                            Image(systemName: Attachments.icon(forName: f.name)).font(.system(size: 10, weight: .semibold))
                        }
                        Text(f.name + (f.truncated ? " (tronqué)" : "")).font(Term.mono(11)).lineLimit(1)
                        Button { vm.removeFile(f.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Retirer \(f.name)")
                    }
                    .foregroundColor(Term.text)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Term.panelElevated))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Term.accent.opacity(0.4), lineWidth: 1))
                    }
                }
                if vm.mediaLoading > 0 {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.horizontal, 8)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    /// Image ou vidéo jointe : miniature visible, un toucher ouvre la visionneuse plein écran.
    private func mediaTile(_ f: PendingFile) -> some View {
        Button { viewerFile = f } label: {
            ZStack {
                if let thumb = f.thumbnail {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                }
                if f.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(8)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.accent.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .padding(.trailing, 6)
        .overlay(alignment: .topTrailing) {
            Button { vm.removeFile(f.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Term.onAccent)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Term.muted))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Retirer \(f.name)")
        }
        .accessibilityLabel("Voir \(f.name)")
    }

    private func normalInputBar(_ scale: CGFloat) -> some View {
        if vm.currentIsReadOnly { return AnyView(readOnlyNotice) }
        return AnyView(VStack(spacing: 6) {
            if !vm.pendingFiles.isEmpty || vm.mediaLoading > 0 { pendingFilesBar }
            normalInputBarContent(scale)
        })
    }

    private var readOnlyNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye")
                .font(.system(size: 12, weight: .semibold))
            Text("Lecture seule : ce projet est partagé avec toi en lecture.")
                .font(Term.mono(12))
        }
        .foregroundColor(Term.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
    }

    private var tierPicker: some View {
        Menu {
            ForEach(ReplyTier.allCases) { option in
                Button {
                    if vm.replyTier != option { Haptics.play(.navigation) }
                    vm.replyTier = option
                } label: {
                    Label(
                        option.label + (vm.replyTier == option ? "" : " — " + option.hint),
                        systemImage: vm.replyTier == option ? "checkmark.circle.fill" : option.icon
                    )
                }
            }
        } label: {
            Image(systemName: vm.replyTier.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Term.accent)
                .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Term.accent.opacity(0.35), lineWidth: 1)
            )
        }
        .accessibilityLabel("Palier de réponse : \(vm.replyTier.label)")
    }

    private func normalInputBarContent(_ scale: CGFloat) -> some View {
        let hasText = !vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSend = hasText || dictation.isRecording || !vm.pendingFiles.isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            if !dictation.isRecording { tierPicker }
            // « + » : en dehors de la zone de texte, dans un rond comme le micro.
            if !dictation.isRecording {
                Menu {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Images et vidéos", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        showFilePicker = true
                    } label: {
                        Label("Fichiers", systemImage: "doc")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15 * scale, weight: .semibold))
                        .foregroundStyle(Term.text)
                        .frame(width: 36 * scale, height: 36 * scale)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
                }
                .accessibilityLabel("Ajouter une pièce jointe")
            }
            HStack(alignment: .center, spacing: 8) {
                if dictation.isRecording {
                    // Pendant la dictée, la zone affiche le signal capté, comme une piste audio.
                    DictationWaveform(levels: dictation.levels)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                } else {
                    Text(">_")
                        .font(.system(size: 12 * scale, weight: .bold, design: .rounded))
                        .foregroundColor(Term.accent)
                        .padding(.leading, 13)
                    TextField(editingMessageID != nil ? "Modifie ton message…" : "écris un message…", text: $vm.input, axis: .vertical)
                        .focused($inputFocused)
                        .font(Term.mono(15 * scale))
                        .foregroundColor(Term.text)
                        .lineLimit(1...6)
                        .padding(.vertical, 10)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minHeight: 36 * scale, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.background))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(dictation.isRecording ? Term.accent.opacity(0.65) : Term.border, lineWidth: 1)
            )

            // Micro : juste à gauche du bouton d'envoi.
            // Micro : démarre la dictée, puis devient un carré qui l'arrête sans envoyer.
            Button {
                toggleDictation()
            } label: {
                Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(dictation.isRecording ? Color.white : Term.text)
                    .frame(width: 36 * scale, height: 36 * scale)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(dictation.isRecording ? Color.red : Term.panelElevated))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(dictation.isRecording ? Color.clear : Term.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictation.isRecording ? "Arrêter la dictée" : "Dicter le message")

            // Dans ce chat, pendant une génération : le bouton d'arrêt remplace celui d'envoi.
            // Exception : pendant la modification d'un message, l'envoi reste là pour
            // valider la modification (le serveur arrête alors proprement la génération).
            // Hors génération : envoi (ou mise en file d'attente si un autre chat génère).
            if vm.isWriting && editingMessageID == nil {
                Button { vm.stopGeneration() } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.danger.opacity(0.14))
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12 * scale, weight: .bold))
                            .foregroundColor(Term.danger)
                    }
                    .frame(width: 36 * scale, height: 36 * scale)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.danger.opacity(0.55), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Arrêter la génération")
            } else {
                Button(action: sendCurrent) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(canSend ? Term.accent : Term.panelElevated)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15 * scale, weight: .bold))
                            .foregroundColor(canSend ? Term.onAccent : Term.muted)
                    }
                    .frame(width: 36 * scale, height: 36 * scale)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(canSend ? Color.clear : Term.border, lineWidth: 1))
                }
                .disabled(!canSend)
                .accessibilityLabel("Envoyer")
            }
        }
    }

    /// Petite barre au-dessus de la saisie : « Modification d'un message », crayon à droite.
    private func editHintBar(_ scale: CGFloat) -> some View {
        HStack(spacing: 8) {
            Button {
                Haptics.play(.navigation)
                editingMessageID = nil
                vm.input = ""
                inputFocused = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundColor(Term.muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Annuler la modification")

            Spacer(minLength: 0)
            Text("Modification d'un message")
                .font(Term.mono(11 * scale))
                .foregroundColor(Term.accent)
            Spacer(minLength: 0)

            Image(systemName: "pencil")
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundColor(Term.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.accent.opacity(0.45), lineWidth: 1))
    }

    private func toggleDictation() {
        Haptics.play(.navigation)
        if dictation.isRecording {
            dictation.stop()
        } else {
            dictationBase = vm.input
            inputFocused = false
            dismissKeyboard()
            dictation.toggle()
        }
    }

    /// Texte de la saisie avant la dictée, suivi de ce qui vient d'être dicté.
    private func composedDictation(_ spoken: String) -> String {
        if spoken.isEmpty { return dictationBase }
        if dictationBase.isEmpty { return spoken }
        return dictationBase.hasSuffix(" ") ? dictationBase + spoken : dictationBase + " " + spoken
    }

    private func sendCurrent() {
        if dictation.isRecording {
            dictation.stop()
            vm.input = composedDictation(dictation.transcript)
        }
        if editingMessageID != nil { confirmEdit(); return }
        let text = vm.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !vm.pendingFiles.isEmpty else { return }
        inputFocused = false
        Haptics.play(.navigation)
        vm.send()
        scrollRequest += 1
        dictationBase = ""
        dictation.resetTranscript()
    }

    private func confirmEdit() {
        guard let id = editingMessageID else { return }
        let text = vm.input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        editingMessageID = nil
        editText = ""
        vm.input = ""
        inputFocused = false
        Haptics.play(.navigation)
        scrollRequest += 1
        Task { await vm.editAndResend(messageID: id, text: text) }
    }
}

/// Un message : l'utilisateur à droite dans une bulle, Syntax à gauche sans bulle.
/// Les options sont affichées sous chaque message (et aussi au menu « … » pour l'IA).
struct MessageView: View {
    @AppStorage(AppSettings.styleKey) private var styleRaw = "classique"
    let message: Message
    let aiFont: AIFont
    let scale: CGFloat
    let showCursor: Bool
    let speaking: Bool
    let busy: Bool
    let isEditing: Bool
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onRetry: () -> Void
    let onSpeak: () -> Void
    let onToggleActivity: (String) -> Void

    var body: some View {
        if message.role == "user" {
            userMessage
        } else {
            assistantMessage
        }
    }

    // MARK: Messages utilisateur

    private var userMessage: some View {
        if styleRaw == "terminal" {
            return AnyView(terminalUserMessage)
        }
        return AnyView(bubbleUserMessage)
    }

    /// Style terminal : ton message est une ligne de commande, précédée de « $ ».
    private var terminalUserMessage: some View {
        VStack(alignment: .leading, spacing: 4) {
            UserImagesView(imageIDs: message.imageIDs, imageData: message.imageData)
                .padding(.leading, 20)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("$")
                    .font(Term.mono(15 * scale))
                    .foregroundColor(Term.accent)
                Text(Attachments.parse(message.text).body)
                    .font(Term.mono(15 * scale))
                    .foregroundColor(Term.text)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            AttachmentChips(names: Attachments.parse(message.text).files)
                .padding(.leading, 20)
            if message.queued {
                Text("en attente d'envoi")
                    .font(Term.mono(11))
                    .foregroundColor(Term.accent)
                    .padding(.leading, 20)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Term.accent.opacity(0.10))
        .overlay(alignment: .leading) {
            Rectangle().fill(Term.accent).frame(width: 2)
        }
    }

    private var bubbleUserMessage: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                UserImagesView(imageIDs: message.imageIDs, imageData: message.imageData)
                Text(Attachments.parse(message.text).body)
                    .font(Term.mono(15 * scale))
                    .foregroundColor(Term.text)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(Term.panelElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(message.queued ? Term.accent.opacity(0.75) : Term.border.opacity(0.55),
                                    style: StrokeStyle(lineWidth: 1, dash: message.queued ? [4, 3] : []))
                    )
                    .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)

                AttachmentChips(names: Attachments.parse(message.text).files)

                if message.queued {
                    HStack(spacing: 5) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .semibold))
                        Text("En attente d'envoi")
                            .font(Term.mono(11))
                    }
                    .foregroundColor(Term.accent)
                    .padding(.trailing, 2)
                }

                if !isEditing {
                    HStack(spacing: 5) {
                        actionChip("Copier", icon: "doc.on.doc", action: onCopy)
                        actionChip("Modifier", icon: "pencil", action: onEdit)
                    }
                    .padding(.trailing, 2)
                }
            }
        }
        .contextMenu {
            Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
            Button { onEdit() } label: { Label("Modifier", systemImage: "pencil") }
            Divider()
            saveToMenuItems
        }
    }

    // MARK: Ajouter le message à une note, une tâche ou un rappel

    /// Première ligne du message, utilisée comme titre.
    private var saveTitle: String {
        let first = message.text.split(separator: "\n").first.map(String.init) ?? message.text
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Message de Syntax" : String(trimmed.prefix(60))
    }

    @ViewBuilder
    private var saveToMenuItems: some View {
        Button {
            Haptics.play(.navigation)
            _ = NotesStore.shared.create(title: saveTitle, body: message.text)
        } label: { Label("Ajouter à une note", systemImage: "note.text") }
        Button {
            Haptics.play(.navigation)
            _ = ToDoStore.shared.create(title: saveTitle)
        } label: { Label("Ajouter à mes tâches", systemImage: "checklist") }
        Button {
            Haptics.play(.navigation)
            let nineAM = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 9, minute: 0), matchingPolicy: .nextTime)
                ?? Date().addingTimeInterval(3600)
            ReminderStore.shared.create(title: saveTitle, date: nineAM)
        } label: { Label("Créer un rappel à 9 h", systemImage: "bell") }
    }

    // MARK: Réponses de Syntax

    /// Curseur d'écriture : seulement pendant que la réponse s'écrit réellement
    /// (jamais pendant une réflexion ou un outil en cours).
    private var showsAnswerCursor: Bool {
        showCursor && !message.activities.contains { $0.running }
    }

    private var assistantMessage: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Journal d'activité style terminal : « Réflexion » et outils, dans l'ordre.
            // Chaque ligne est cliquable et se déplie : texte de la réflexion, sous-étapes
            // (ex. « site visité : … »), paramètres et résultat d'un outil.
            // La réflexion n'apparaît jamais dans le corps de la réponse.
            if !message.activities.isEmpty {
                TerminalActivityLog(
                    activities: message.activities,
                    isLive: showCursor || message.activities.contains { $0.running },
                    onToggle: onToggleActivity
                )
            }

            if message.activities.contains(where: { $0.kind == .tool && $0.running && ($0.label.lowercased().contains("image") || $0.icon == "photo") }) {
                ImageGenerationPlaceholder(label: "Création de l’image en cours…")
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            if message.cancelled {
                HStack(spacing: 8) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Term.danger)
                    Text("Génération annulée")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Term.text)
                    if !message.text.isEmpty || !message.activities.isEmpty {
                        Text("· conservée")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Term.muted)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Term.danger.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Term.danger.opacity(0.28), lineWidth: 1)
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // Réponse rendue en Markdown (gras, titres, listes, code, tableaux…) ; le curseur
            // de streaming est dessiné par MarkdownView, à la toute fin du dernier bloc.
            // Le menu contextuel (copier/réessayer/lecture) est posé ici, pas sur tout le
            // message : un appui long sur le journal d'activité ne doit pas l'ouvrir.
            if !message.text.isEmpty {
                MarkdownView(text: message.text, font: aiFont, scale: scale, trailingCursor: showsAnswerCursor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
                        Button { onRetry() } label: { Label("Réessayer", systemImage: "arrow.clockwise") }
                            .disabled(busy)
                        Button { onSpeak() } label: { Label("Lecture à voix haute", systemImage: "speaker.wave.2.fill") }
                        Divider()
                        saveToMenuItems
                    }
            }

            // Les boutons n'apparaissent qu'une fois la réponse complète : pendant que ce
            // message précis est en cours d'écriture, seul le journal d'activité est visible.
            if !message.text.isEmpty && !showCursor {
                assistantActions
            }
        }
    }

    private var assistantActions: some View {
        // Pas de ScrollView : les options restent fixes (aucun glissement latéral possible).
        HStack(spacing: 5) {
            Group {
                actionChip("Copier", icon: "doc.on.doc", action: onCopy)
                actionChip("Réessayer", icon: "arrow.clockwise", action: onRetry, disabled: busy)
                actionChip("Lecture à voix haute",
                           icon: speaking ? "stop.fill" : "speaker.wave.2.fill",
                           action: onSpeak,
                           active: speaking)

                // « ... » : mêmes options que sous la réponse, avec icônes. Toujours cliquable.
                // Même empreinte que les autres puces (icône dans un cadre fixe + même padding),
                // pour que les 4 boutons aient exactement la même taille.
                Menu {
                    Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
                    Button { onRetry() } label: { Label("Réessayer", systemImage: "arrow.clockwise") }
                        .disabled(busy)
                    Button { onSpeak() } label: { Label("Lecture à voix haute", systemImage: "speaker.wave.2.fill") }
                    Divider()
                    saveToMenuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: Self.chipIconSide, height: Self.chipIconSide)
                        .foregroundColor(Term.muted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Term.panel.opacity(0.85)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Term.border.opacity(0.8), lineWidth: 1)
                        )
                }
                .accessibilityLabel("Plus d'options")
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
    }

    /// Côté du cadre fixe dans lequel chaque icône est centrée : neutralise les largeurs
    /// différentes des glyphes SF Symbols (ex. « doc.on.doc » bien plus large qu'« ellipsis »)
    /// pour que copier/réessayer/lecture/« … » fassent tous la même taille.
    private static let chipIconSide: CGFloat = 16

    private func actionChip(_ title: String, icon: String, action: @escaping () -> Void,
                            active: Bool = false, disabled: Bool = false) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: Self.chipIconSide, height: Self.chipIconSide)
        }
        .buttonStyle(ActionChipButtonStyle(active: active))
        .accessibilityLabel(title)
        .disabled(disabled)
    }
}

/// Journal d'activité d'une réponse, façon terminal : lignes reliées (`├─`/`└─`) qui
/// apparaissent avec un léger glissement et se résolvent en direct (spinner → ✓/✗).
/// Une ligne dépliée montre le texte de la réflexion ou, pour un outil, ses sous-étapes
/// (ex. « site visité : … »), ses paramètres et son résultat.
struct TerminalActivityLog: View {
    let activities: [Activity]
    var isLive: Bool = false
    let onToggle: (String) -> Void
    @State private var expanded = false

    private var reasoningCount: Int {
        activities.filter { $0.kind == .reasoning }.count
    }

    private var searchCount: Int {
        activities.filter {
            $0.kind == .tool && ($0.icon == "search" || $0.label.lowercased().contains("recherche"))
        }.count
    }

    private var otherToolCount: Int {
        max(0, activities.filter { $0.kind == .tool }.count - searchCount)
    }

    private var sublineCount: Int {
        activities.reduce(0) { $0 + $1.sublines.count }
    }

    private var summaryText: String {
        var parts: [String] = []
        if reasoningCount > 0 {
            parts.append("\(reasoningCount) réflexion\(reasoningCount > 1 ? "s" : "")")
        }
        if searchCount > 0 {
            parts.append("\(searchCount) recherche\(searchCount > 1 ? "s" : "") web")
        }
        if otherToolCount > 0 {
            parts.append("\(otherToolCount) outil\(otherToolCount > 1 ? "s" : "")")
        }
        return parts.isEmpty ? "\(activities.count) étape\(activities.count > 1 ? "s" : "")" : parts.joined(separator: " · ")
    }

    private var badgeIcons: [String] {
        var icons: [String] = []
        if reasoningCount > 0 { icons.append("sparkles") }
        if searchCount > 0 { icons.append("magnifyingglass") }
        if otherToolCount > 0 { icons.append("wrench.and.screwdriver") }
        return icons.isEmpty ? ["circle.dotted"] : icons
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isLive {
                timelineList
            } else {
                Button {
                    withAnimation(Motion.crisp) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        HStack(spacing: -4) {
                            ForEach(badgeIcons, id: \.self) { symbol in
                                Image(systemName: symbol)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Term.muted)
                                    .frame(width: 17, height: 17)
                                    .background(Circle().fill(Term.panelElevated))
                                    .overlay(Circle().strokeBorder(Term.background, lineWidth: 1))
                            }
                        }

                        Text(summaryText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Term.muted)
                            .lineLimit(1)

                        if sublineCount > 0 {
                            Text("· \(sublineCount)")
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(Term.muted.opacity(0.72))
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Term.muted.opacity(0.75))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Term.panel.opacity(0.85)))
                    .overlay(
                        Capsule().strokeBorder(expanded ? Term.accent.opacity(0.35) : Term.border.opacity(0.75), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                if expanded {
                    timelineList
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var timelineList: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(activities.enumerated()), id: \.element.id) { index, activity in
                TerminalActivityLine(
                    activity: activity,
                    isLast: index == activities.count - 1,
                    onTap: { onToggle(activity.id) }
                )
            }
        }
        .padding(.vertical, 2)
        .padding(.leading, 14)
    }
}

/// Une activité (réflexion ou outil) : spinner pendant l'exécution, ✓ ou ✗ à la fin.
/// Un tap la déplie pour lire la réflexion ou voir les détails de l'outil.
struct TerminalActivityLine: View {
    let activity: Activity
    let isLast: Bool
    let onTap: () -> Void
    @State private var visible = false

    private var isReasoning: Bool { activity.kind == .reasoning }

    private var hasDetails: Bool {
        if isReasoning { return !activity.text.isEmpty }
        return !activity.args.isEmpty || !activity.result.isEmpty || !activity.sublines.isEmpty
    }

    private var title: String { activity.label + (activity.running ? "…" : "") }

    private var titleColor: Color {
        if activity.failed { return Term.danger }
        return activity.running ? Term.text : Term.muted
    }

    private var iconColor: Color {
        if activity.failed { return Term.danger }
        return activity.running || isReasoning ? Term.accent : Term.muted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: onTap) {
                HStack(alignment: .center, spacing: 6) {
                    Text(isLast ? "└─" : "├─")
                        .foregroundColor(Term.accent.opacity(0.7))
                    status
                    ActivityIcon(key: activity.icon, fallback: isReasoning ? "brain" : "wrench.and.screwdriver")
                        .foregroundColor(iconColor)
                    Group {
                        if activity.running {
                            ActivityShimmerText(value: title)
                        } else {
                            Text(title).foregroundColor(titleColor)
                        }
                    }
                    .lineLimit(2)
                    if hasDetails {
                        Text(activity.expanded ? "▾" : "▸")
                            .foregroundColor(Term.muted)
                    }
                    Spacer(minLength: 0)
                }
                .font(Term.mono(11))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasDetails)
            .accessibilityLabel(title)

            // Réflexion en cours : aperçu sur une ligne accroché à la ligne « Réflexion »,
            // jamais dans le corps de la réponse.
            if isReasoning, activity.running, !activity.expanded, !activity.text.isEmpty {
                Text(livePreview(activity.text))
                    .font(Term.mono(11))
                    .foregroundColor(Term.muted.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 42)
                    .accessibilityHidden(true)
            }

            if activity.expanded && hasDetails {
                expandedPanel
                    .padding(.leading, 18)
            }
        }
        .opacity(visible ? 1 : 0)
        .offset(x: visible ? 0 : -6)
        .onAppear {
            withAnimation(.easeOut(duration: 0.22)) { visible = true }
        }
        .animation(.easeInOut(duration: 0.18), value: activity.running)
        // Ouverture en douceur ; fermeture instantanée (tout se cache d'un coup).
        .animation(activity.expanded ? .easeInOut(duration: 0.18) : nil, value: activity.expanded)
        .animation(.easeInOut(duration: 0.18), value: activity.failed)
        .animation(.easeInOut(duration: 0.18), value: activity.sublines.count)
    }

    @ViewBuilder
    private var status: some View {
        if activity.running {
            TerminalSpinner(size: 11)
        } else if activity.failed {
            Text("✗").foregroundColor(Term.danger)
        } else {
            Text("✓").foregroundColor(Term.ok)
        }
    }

    /// Dernière ligne non vide de la réflexion en cours (l'affichage garde la fin).
    private func livePreview(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).last.map(String.init) ?? text
        let clean = line.trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "…" : clean
    }

    @ViewBuilder
    private var expandedPanel: some View {
        if isReasoning {
            // Texte de la réflexion : panneau à barre d'accent, sélectionnable.
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(Term.accent.opacity(0.55))
                    .frame(width: 2)
                Text(activity.text)
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panel.opacity(0.78)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Term.border.opacity(0.6), lineWidth: 1)
            )
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if !activity.args.isEmpty {
                    detailLine(prefix: "$", text: activity.args, color: Term.muted)
                }
                if !activity.sublines.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(activity.sublines.enumerated()), id: \.element.id) { index, sub in
                            TerminalActivitySubline(sub: sub, isLast: index == activity.sublines.count - 1)
                        }
                    }
                    .padding(.vertical, 1)
                }
                if !activity.result.isEmpty {
                    detailLine(prefix: "→", text: activity.result,
                               color: activity.failed ? Term.danger : Term.text.opacity(0.85))
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panel.opacity(0.78)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Term.border.opacity(0.6), lineWidth: 1)
            )
        }
    }

    private func detailLine(prefix: String, text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(prefix).foregroundColor(Term.accent.opacity(0.8))
            Text(text)
                .foregroundColor(color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(Term.mono(11))
    }
}

/// Sous-étape dépliée d'une activité (ex. « site visité : example.com » avec le titre
/// de la page), reliée comme une branche du terminal.
struct TerminalActivitySubline: View {
    let sub: ActivitySubline
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            Text(isLast ? "└─" : "├─")
                .foregroundColor(Term.accent.opacity(0.5))
            ActivityIcon(key: sub.icon, fallback: "circle")
                .foregroundColor(Term.accent.opacity(0.85))
            VStack(alignment: .leading, spacing: 1) {
                Text(sub.label)
                    .foregroundColor(Term.text.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                if !sub.detail.isEmpty {
                    Text(sub.detail)
                        .foregroundColor(Term.muted)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .font(Term.mono(11))
    }
}

/// Icône d'une activité ou d'une sous-étape, à partir de la clé envoyée par le serveur
/// (mappée vers un SF Symbol ; repli si la clé est inconnue).
struct ActivityIcon: View {
    let key: String
    var fallback: String = "wrench.and.screwdriver"

    var body: some View {
        Image(systemName: Self.symbol(for: key) ?? fallback)
            .font(.system(size: 10, weight: .semibold))
            .frame(width: 13, height: 13)
            .accessibilityHidden(true)
    }

    static func symbol(for key: String) -> String? {
        switch key {
        case "calculator": return "function"
        case "clock": return "clock"
        case "weather": return "cloud.sun"
        case "convert": return "arrow.left.arrow.right"
        case "globe": return "globe"
        case "memory": return "brain.head.profile"
        case "reflection": return "brain"
        case "search": return "magnifyingglass"
        case "engine": return "network"
        case "shield": return "hand.raised"
        case "tool": return "wrench.and.screwdriver"
        default: return nil
        }
    }
}

/// Animation terminal : un spinner en braille (et un curseur clignotant optionnel).
struct TerminalSpinner: View {
    var showCursor: Bool
    var size: CGFloat = 12
    private let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

    init(showCursor: Bool = false, size: CGFloat = 12) {
        self.showCursor = showCursor
        self.size = size
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let frame = frames[Int(t * 12) % frames.count]
            let cursorOn = Int(t * 2) % 2 == 0
            HStack(spacing: 4) {
                Text(frame).foregroundColor(Term.accent)
                if showCursor {
                    Rectangle()
                        .fill(Term.accent)
                        .frame(width: 7, height: 12)
                        .opacity(cursorOn ? 1 : 0)
                }
            }
            .font(Term.mono(size))
        }
    }
}

enum Starters {
    static let all: [String] = [
        "Explique-moi un concept simplement",
        "Aide-moi à écrire un message",
        "Propose-moi 5 idées de projet",
        "Fais-moi un plan pour apprendre Swift",
        "Quelle heure est-il à Paris ?",
        "Quel temps fait-il à Paris ?",
        "Combien font 12,5 × 4 + 3 ?",
        "Convertis 10 miles en kilomètres",
    ]
}


/// Ferme le clavier, où que l'on tape hors de la zone de saisie.
func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

private struct SyntaxStarterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
