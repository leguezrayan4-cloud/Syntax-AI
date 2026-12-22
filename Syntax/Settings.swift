import SwiftUI
import UIKit
import LocalAuthentication

enum AppSettings {
    static let appearanceKey = "appearanceMode"
    static let textSizeKey = "textSizeOption"
    static let faceIDKey = "faceIDEnabled"
    static let openLastChatKey = "openLastChat"
    static let speechSpeedKey = "speechSpeed"
    static let accentKey = "accentChoice"
    /// « classique » : conversation épurée, style moderne Syntax.
    static let styleKey = "chatStyle"
    static let replyTierKey = "replyTier"
}

/// Les 4 paliers de réponse (mêmes clés que `tiers.js` côté serveur : le serveur refuse
/// toute autre valeur et retombe sur le palier du compte). Choisi dans la barre de saisie,
/// envoyé avec chaque message pour ce message précis (pas lié au compte ni à la conversation).
enum ReplyTier: String, CaseIterable, Identifiable {
    case free, trust, pro, code

    var id: String { rawValue }

    var label: String {
        switch self {
        case .free: return "Syntax Free"
        case .trust: return "Syntax Trust"
        case .pro: return "Syntax Pro"
        case .code: return "Syntax Code"
        }
    }

    /// Libellé court affiché dans le bouton de la barre de saisie.
    var shortLabel: String {
        switch self {
        case .free: return "Free"
        case .trust: return "Trust"
        case .pro: return "Pro"
        case .code: return "Code"
        }
    }

    var hint: String {
        switch self {
        case .free: return "Rapide, réflexion minimale."
        case .trust: return "Équilibré entre rapidité et profondeur."
        case .pro: return "Réflexion approfondie, la meilleure qualité."
        case .code: return "Modèle dédié au code : réponses précises, code complet."
        }
    }

    /// Icône SF Symbol propre à ce palier (Code se distingue visuellement des trois autres).
    var icon: String {
        switch self {
        case .free, .trust, .pro: return "bolt.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "Système"
    case light = "Clair"
    case dark = "Sombre"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }
}

enum TextSizeOption: String, CaseIterable, Identifiable {
    case system, small, normal, large, xlarge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Système"
        case .small: return "Petit"
        case .normal: return "Normal"
        case .large: return "Grand"
        case .xlarge: return "Très grand"
        }
    }

    var range: ClosedRange<DynamicTypeSize> {
        switch self {
        case .system: return .xSmall ... .accessibility5
        case .small: return .xSmall ... .medium
        case .normal: return .small ... .large
        case .large: return .large ... .xxLarge
        case .xlarge: return .xLarge ... .accessibility5
        }
    }

    /// Multiplicateur appliqué aux textes à taille fixe (police IA, saisie, messages).
    var scale: CGFloat {
        switch self {
        case .system: return 1.0
        case .small: return 0.9
        case .normal: return 1.0
        case .large: return 1.12
        case .xlarge: return 1.25
        }
    }
}

/// Les 3 polices proposées pour les réponses de l'IA.
enum AIFont: String, CaseIterable, Identifiable {
    // Mêmes valeurs stockées que l'ancienne version.
    case nunito = "nunito"
    case robotoSlab = "robotoSlab"
    case jetBrainsMono = "jetBrainsMono"

    static let selectedKey = "aiFont"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nunito: return "Nunito"
        case .robotoSlab: return "Roboto Slab"
        case .jetBrainsMono: return "JetBrains Mono"
        }
    }

    var subtitle: String {
        switch self {
        case .nunito: return "Arrondie et douce"
        case .robotoSlab: return "À empattements, posée"
        case .jetBrainsMono: return "Monospace, technique"
        }
    }

    var postScriptName: String {
        switch self {
        case .nunito: return "Nunito-Regular"
        case .robotoSlab: return "RobotoSlab-Regular"
        case .jetBrainsMono: return "JetBrainsMonoRoman-Regular"
        }
    }

    /// Mot-clé de la famille, pour retrouver la police même si le nom exact diffère.
    private var familyKeyword: String {
        switch self {
        case .nunito: return "nunito"
        case .robotoSlab: return "roboto slab"
        case .jetBrainsMono: return "jetbrains"
        }
    }

    /// Nom réellement disponible dans iOS : le nom PostScript exact, sinon la première police de la famille.
    var resolvedFontName: String {
        if UIFont(name: postScriptName, size: 12) != nil { return postScriptName }
        if let family = UIFont.familyNames.first(where: { $0.lowercased().contains(familyKeyword) }),
           let name = UIFont.fontNames(forFamilyName: family).first {
            return name
        }
        return postScriptName
    }

    func font(size: CGFloat) -> Font {
        .custom(resolvedFontName, size: size)
    }
}

/// Vitesse de la lecture à voix haute.
enum SpeechSpeed: String, CaseIterable, Identifiable {
    case slow, normal, fast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slow: return "Lent"
        case .normal: return "Normal"
        case .fast: return "Rapide"
        }
    }

    var rate: Float {
        switch self {
        case .slow: return 0.4
        case .normal: return 0.5
        case .fast: return 0.6
        }
    }

    static var current: SpeechSpeed {
        SpeechSpeed(rawValue: UserDefaults.standard.string(forKey: AppSettings.speechSpeedKey) ?? "") ?? .normal
    }
}

struct SettingsView: View {
    @ObservedObject var app: AppModel
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSizeRaw = TextSizeOption.system.rawValue
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(AppSettings.openLastChatKey) private var openLastChat = true
    @AppStorage(ToastCenter.enabledKey) private var toastsEnabled = true
    @AppStorage(ToastCenter.durationKey) private var toastDuration: Double = 3

    @State private var faceID = Session.faceIDEnabled
    @State private var faceIDBusy = false
    @State private var faceIDMessage: String?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.speechSpeedKey) private var speechSpeedRaw = SpeechSpeed.normal.rawValue
    @State private var showTasks = false
    @State private var showInstructions = false
    @AppStorage("voiceMode") private var voiceModeRaw = "auto"
    @StateObject private var voicePreview = SpeechOutput()
    @AppStorage(AppSettings.accentKey) private var accentRaw = AccentChoice.red.rawValue
    @AppStorage(AppSettings.styleKey) private var styleRaw = "classique"

    private var selectedFont: AIFont { AIFont(rawValue: aiFontRaw) ?? .nunito }
    private var appearance: AppearanceMode { AppearanceMode(rawValue: appearanceRaw) ?? .system }
    private var textSize: TextSizeOption { TextSizeOption(rawValue: textSizeRaw) ?? .system }

    /// En-tête des réglages : reste affiché en haut, même en bas de la liste.
    private var settingsHeader: some View {
            HStack {
                Text("Réglages")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(Term.text)
                Spacer()
                Button("OK") {
                    Haptics.play(.navigation)
                    dismiss()
                }
                .font(.system(size: 17))
                .foregroundColor(Term.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Term.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Term.background)
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {

                    profileCard
                    accountSection
                    appearanceSection
                    accessibilitySection
                    securitySection
                    fontSection
                    Text("Version \(AppVersion.current)")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Term.muted.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .top, spacing: 0) { settingsHeader }
        }
        .preferredColorScheme(appearance.colorScheme)
        .sheet(isPresented: $showTasks) { TasksView() }
        .sheet(isPresented: $showInstructions) { InstructionsView() }
        .onAppear { faceID = Session.faceIDEnabled }
    }

    // MARK: - Carte profil (en haut, comme dans les réglages iOS)

    private var profileName: String {
        if app.phase == .user, let name = app.me?.username, !name.isEmpty { return name }
        return "Invité"
    }

    private var profileSubtitle: String {
        if app.phase == .user, let me = app.me { return me.label }
        return "Espace invité"
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Term.accent.opacity(0.2))
                Text(String(profileName.prefix(1)).uppercased())
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(Term.accent)
            }
            .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(profileName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Term.text)
                Text(profileSubtitle)
                    .font(.system(size: 13))
                    .foregroundColor(Term.muted)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Term.muted)
        }
        .padding(14)
        .background(Term.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Compte

    private var accountSection: some View {
        section("Compte") {
            if app.phase == .user, let me = app.me {
                row("pseudo", me.username ?? "-")
                divider
                row("offre", me.label)
                if me.isAdmin == true {
                    divider
                    row("statut", "ADMIN · quotas illimités")
                }
                divider
                row("tokens restants aujourd'hui", me.quota.displayText)
                divider
                Button {
                    Haptics.play(.warning)
                    Task {
                        await app.logout()
                        dismiss()
                    }
                } label: {
                    Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 16))
                        .foregroundColor(.red)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                row("mode", "invité")
                divider
                Button {
                    Haptics.play(.navigation)
                    Task {
                        await app.logout()
                        dismiss()
                    }
                } label: {
                    Label("Se connecter / créer un compte", systemImage: "person.crop.circle.badge.plus")
                        .font(.system(size: 16))
                        .foregroundColor(Term.accent)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Apparence

    private var appearanceSection: some View {
        section("Apparence") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Mode d'apparence")
                    .font(.system(size: 15))
                    .foregroundColor(Term.text)
                HStack(spacing: 8) {
                    ForEach(AppearanceMode.allCases) { mode in
                        choiceChip(title: mode.rawValue, icon: mode.icon, selected: appearance == mode) {
                            appearanceRaw = mode.rawValue
                            Haptics.play(.navigation)
                        }
                    }
                }
            }
            .padding(14)
            divider
            VStack(alignment: .leading, spacing: 10) {
                Text("Taille du texte")
                    .font(.system(size: 15))
                    .foregroundColor(Term.text)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TextSizeOption.allCases) { option in
                            choiceChip(title: option.title, icon: nil, selected: textSize == option) {
                                textSizeRaw = option.rawValue
                                Haptics.play(.navigation)
                            }
                        }
                    }
                }
                Text("Ajuste la taille des réponses, des messages et des contrôles.")
                    .font(.system(size: 13))
                    .foregroundColor(Term.muted)
            }
            .padding(14)
        }
    }

    // MARK: - Accessibilité (vibrations et messages temporaires)

    private var accessibilitySection: some View {
        section("Accessibilité") {
            Toggle(isOn: $hapticsEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Vibrations et retours haptiques", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 16))
                        .foregroundColor(Term.text)
                    Text("Un seul interrupteur : désactivé, aucune vibration ne se déclenche.")
                        .font(.system(size: 13))
                        .foregroundColor(Term.muted)
                }
            }
            .tint(Term.accent)
            .padding(14)
            .onChange(of: hapticsEnabled) { newValue in
                if newValue { Haptics.play(.navigation) }
            }
            divider
            Toggle(isOn: $toastsEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Afficher les messages temporaires", systemImage: "text.bubble")
                        .font(.system(size: 16))
                        .foregroundColor(Term.text)
                    Text("Confirmation discrète en haut de l'écran (copie, suppression, projet…).")
                        .font(.system(size: 13))
                        .foregroundColor(Term.muted)
                }
            }
            .tint(Term.accent)
            .padding(14)
            if toastsEnabled {
                divider
                Stepper(value: $toastDuration, in: 1...10, step: 1) {
                    HStack {
                        Text("Durée des messages")
                            .font(.system(size: 15))
                            .foregroundColor(Term.text)
                        Spacer()
                        Text("\(Int(toastDuration)) s")
                            .font(.system(size: 15))
                            .foregroundColor(Term.accent)
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: - Sécurité (Face ID)

    private var securitySection: some View {
        section("Sécurité") {
            Toggle(isOn: Binding(
                get: { faceID },
                set: { wanted in requestFaceIDChange(wanted) }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Verrouiller l'app avec Face ID", systemImage: "faceid")
                        .font(.system(size: 16))
                        .foregroundColor(Term.text)
                    Text("Face ID (ou le code de l'iPhone) est demandé à chaque lancement, avant d'accéder aux conversations.")
                        .font(.system(size: 13))
                        .foregroundColor(Term.muted)
                }
            }
            .tint(Term.accent)
            .padding(14)
            .disabled(faceIDBusy)
            if faceIDBusy {
                divider
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    Text("Vérification Face ID…")
                        .font(.system(size: 14))
                        .foregroundColor(Term.muted)
                }
                .padding(14)
            }
            if let faceIDMessage {
                divider
                Text(faceIDMessage)
                    .font(.system(size: 13))
                    .foregroundColor(Term.muted)
                    .padding(14)
            }
        }
    }

    private func requestFaceIDChange(_ wanted: Bool) {
        guard !faceIDBusy, wanted != faceID else { return }
        faceIDBusy = true
        faceIDMessage = nil
        let reason = wanted ? "Activer le verrouillage de Syntax" : "Désactiver le verrouillage de Syntax"
        Task { @MainActor in
            let ok = await FaceIDAuth.authenticate(reason: reason)
            faceIDBusy = false
            if ok {
                Session.faceIDEnabled = wanted
                faceID = wanted
                faceIDMessage = wanted
                    ? "Face ID sera demandé au prochain lancement de l'app."
                    : "Le verrouillage de l'app est désactivé."
                Haptics.play(wanted ? .success : .warning)
                ToastCenter.shared.show(.success, wanted ? "Verrouillage Face ID activé" : "Verrouillage Face ID désactivé")
            } else {
                faceID = Session.faceIDEnabled
                faceIDMessage = "Face ID annulé ou indisponible sur cet appareil."
                Haptics.play(.warning)
            }
        }
    }

    // MARK: - Police des réponses

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: 18) {
        section("Style de conversation") {
            HStack(spacing: 8) {
                choiceChip(title: "Conversation Syntax", icon: "bubble.left.and.bubble.right", selected: styleRaw == "classique") {
                    styleRaw = "classique"
                }
                choiceChip(title: "Terminal", icon: "terminal", selected: styleRaw == "terminal") {
                    styleRaw = "terminal"
                }
                Spacer()
            }
            .padding(14)
        }

        section("Couleur de Syntax") {
            HStack(spacing: 12) {
                ForEach(AccentChoice.allCases) { c in
                    Button { accentRaw = c.rawValue } label: {
                        Circle()
                            .fill(c.color)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(Term.text, lineWidth: accentRaw == c.rawValue ? 2 : 0).padding(-4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.title)
                }
                Spacer()
            }
            .padding(14)
        }
        section("Voix") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    choiceChip(title: "Auto (IA)", icon: "sparkles", selected: voiceModeRaw == "auto") {
                        voiceModeRaw = "auto"
                    }
                    choiceChip(title: "Native iOS", icon: "iphone", selected: voiceModeRaw == "native") {
                        voiceModeRaw = "native"
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(SpeechSpeed.allCases) { speed in
                        choiceChip(title: speed.title, icon: nil, selected: speechSpeedRaw == speed.rawValue) {
                            speechSpeedRaw = speed.rawValue
                        }
                    }
                    Spacer()
                }
                Button {
                    Haptics.play(.navigation)
                    if voicePreview.speakingID != nil {
                        voicePreview.stop()
                    } else {
                        voicePreview.speak("Bonjour, je suis Syntax. Voici un aperçu de ma voix.", id: UUID())
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: voicePreview.speakingID != nil ? "stop.fill" : "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(voicePreview.speakingID != nil ? "Arrêter l'aperçu" : "Tester la voix")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(Term.accent)
                }
                .buttonStyle(ActionChipButtonStyle(active: true))
            }
            .padding(14)
        }

        section("Assistant") {
            Button {
                showInstructions = true
            } label: {
                HStack {
                    Text("Instructions personnalisées").font(.system(size: 16)).foregroundColor(Term.text)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundColor(Term.muted)
                }
                .padding(14)
            }
            .buttonStyle(.plain)
        }

        section("Tâches") {
            Button {
                showTasks = true
            } label: {
                HStack {
                    Text("Tâches planifiées").font(.system(size: 16)).foregroundColor(Term.text)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundColor(Term.muted)
                }
                .padding(14)
            }
            .buttonStyle(.plain)
        }

        section("Démarrage") {
            Toggle(isOn: $openLastChat) {
                Text("Ouvrir le dernier chat au lancement")
                    .font(.system(size: 16))
                    .foregroundColor(Term.text)
            }
            .tint(Term.accent)
            .padding(14)
        }

        section("Police des réponses") {
            ForEach(AIFont.allCases) { option in
                if option.id != AIFont.allCases.first?.id { divider }
                Button {
                    aiFontRaw = option.rawValue
                    Haptics.play(.navigation)
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.title).font(.system(size: 16)).foregroundColor(Term.text)
                            Text(option.subtitle).font(.system(size: 13)).foregroundColor(Term.muted)
                            Text("Salut, c'est Syntax. Tu veux quoi ?")
                                .font(option.font(size: 17 * textSize.scale))
                                .foregroundColor(Term.text)
                                .padding(.top, 4)
                        }
                        Spacer()
                        if option == selectedFont {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(Term.accent)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        }
    }

    // MARK: - Composants

    private var divider: some View {
        Rectangle().fill(Term.border).frame(height: 0.5).padding(.leading, 16)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Term.muted)
                .padding(.horizontal, 16)
            VStack(spacing: 0) { content() }
                .background(Term.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 15)).foregroundColor(Term.muted)
            Spacer()
            Text(value).font(.system(size: 16)).foregroundColor(Term.text)
        }
        .padding(14)
    }

    private func choiceChip(title: String, icon: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.system(size: 14))
            }
            .foregroundColor(selected ? Term.onAccent : Term.text)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Term.accent : Term.panelElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(selected ? Color.clear : Term.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
