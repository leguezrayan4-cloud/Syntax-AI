import SwiftUI
import LocalAuthentication
import CoreText

/// Enregistre les polices incluses dans l'app (sinon les réponses restent en police système).
enum BundledFonts {
    static func register() {
        let names = ["Nunito-Regular", "RobotoSlab-Regular", "JetBrainsMono-Regular", "EduVICWANTHand-Regular"]
        for name in names {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            if let url {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

/// État global : connexion, invité, verrouillage Face ID au lancement.
@MainActor
final class AppModel: ObservableObject {
    enum Phase { case loading, signedOut, guest, user }

    @Published var phase: Phase = .loading
    @Published var me: MeInfo?
    @Published var locked: Bool
    @Published var unlocking = false
    @Published var lockError: String?
    @Published var authError: String?
    /// Déclenche une courte animation de bienvenue juste après une connexion réussie
    /// (compte ou invité), avant d'afficher l'app. Remis à `false` par l'overlay lui-même.
    @Published var justAuthenticated = false

    init() {
        // Comme l'ancienne version : si Face ID est activé, l'app démarre verrouillée
        // et demande immédiatement Face ID avant de montrer les conversations.
        locked = Session.faceIDEnabled
        // Dès que le réseau revient, si on était entré en invité hors-ligne (sans jamais
        // avoir parlé au serveur), on resynchronise pour récupérer le vrai quota/identifiant.
        NetworkMonitor.shared.onReconnect { [weak self] in
            guard let self, self.pendingGuestSync else { return }
            Task { @MainActor in await self.refreshMe() }
        }
    }

    /// Durée minimale de l'écran de chargement : sans elle, il disparaîtrait avant d'être vu
    /// quand la connexion est instantanée (ex. pas de compte enregistré).
    private static let minimumLoadingSeconds: Double = 1.2

    /// Dernier type de compte connu (user / guest), pour ouvrir l'app hors ligne.
    private static let lastKindKey = "lastAccountKind"
    private static let cachedMeKey = "cachedMeInfo"
    /// Vrai si on est entré en mode invité hors-ligne sans jamais avoir pu joindre le serveur :
    /// il faudra re-synchroniser (quota réel, identifiant serveur…) dès que le réseau revient.
    @Published private(set) var pendingGuestSync = false

    func bootstrap() async {
        let start = Date()
        if Session.token == nil {
            phase = .loading
        } else {
            await refreshMe(animated: false)
        }
        let remaining = Self.minimumLoadingSeconds - Date().timeIntervalSince(start)
        if remaining > 0 {
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        }
        if Session.token == nil { phase = .signedOut }
        else if let info = me { phase = info.kind == "user" ? .user : .guest }
    }

    func refreshMe(animated: Bool = true) async {
        do {
            let info = try await API.send(MeInfo.self, "GET", "api/me")
            me = info
            pendingGuestSync = false
            UserDefaults.standard.set(info.kind, forKey: Self.lastKindKey)
            SecureStore.save(Self.cachedMeKey, info)
            // Au démarrage, la phase finale est posée par bootstrap() après la durée minimale.
            if animated { phase = info.kind == "user" ? .user : .guest }
        } catch let err as APIError where err.status == 401 || err.status == 403 {
            // Le serveur refuse vraiment la session : il faut se reconnecter.
            Session.token = nil
            me = nil
            phase = .signedOut
            authError = "Session expirée, reconnecte-toi."
        } catch {
            // Serveur injoignable (hors ligne, serveur en veille) : on garde la session et on ouvre
            // l'app avec le cache local, au lieu de déconnecter l'utilisateur.
            if let kind = UserDefaults.standard.string(forKey: Self.lastKindKey) {
                me = SecureStore.load(Self.cachedMeKey, as: MeInfo.self) ?? me
                phase = kind == "user" ? .user : .guest
            } else {
                phase = .signedOut
                authError = "Pas de connexion au serveur. Réessaie quand il sera disponible."
            }
        }
    }

    /// Place l'app en mode invité uniquement local, sans serveur : utilisé quand on tente
    /// `continueAsGuest()` sans réseau et qu'aucune session (même invité) n'a jamais réussi
    /// à joindre le serveur auparavant. Le quota affiché est provisoire ; `pendingGuestSync`
    /// déclenchera une vraie synchronisation dès que la connexion reviendra.
    private func enterOfflineGuestSession() {
        let placeholder = MeInfo(
            kind: "guest",
            username: nil,
            tier: "guest",
            label: "Invité (hors-ligne)",
            quota: Quota(daily: 0, used: 0, left: 0, unlimited: true),
            isAdmin: false
        )
        me = placeholder
        pendingGuestSync = true
        UserDefaults.standard.set("guest", forKey: Self.lastKindKey)
        SecureStore.save(Self.cachedMeKey, placeholder)
        phase = .guest
    }

    func auth(username: String, password: String, register: Bool) async {
        authError = nil
        do {
            let path = register ? "api/auth/register" : "api/auth/login"
            let reply = try await API.send(AuthReply.self, "POST", path,
                                           body: ["username": username, "password": password])
            Session.token = reply.token
            let wasSignedOut = phase == .signedOut
            await refreshMe()
            if wasSignedOut && phase != .signedOut { justAuthenticated = true }
        } catch {
            authError = error.localizedDescription
        }
    }

    func continueAsGuest() async {
        authError = nil
        let wasSignedOut = phase == .signedOut
        if !NetworkMonitor.shared.isOnline {
            // Pas de réseau du tout : inutile de tenter l'appel, on ouvre directement
            // une session invité locale (cache si on en a déjà une, sinon nouvelle).
            if UserDefaults.standard.string(forKey: Self.lastKindKey) != nil,
               let cached = SecureStore.load(Self.cachedMeKey, as: MeInfo.self) {
                me = cached
                phase = cached.kind == "user" ? .user : .guest
            } else {
                enterOfflineGuestSession()
            }
        } else {
            await refreshMe()
        }
        if wasSignedOut && phase != .signedOut { justAuthenticated = true }
    }

    func logout() async {
        LocalCache.clear()
        UserDefaults.standard.removeObject(forKey: Self.lastKindKey)
        _ = try? await API.send(OKReply.self, "POST", "api/auth/logout")
        Session.token = nil
        me = nil
        phase = .signedOut
    }

    /// Utilisé uniquement au lancement (ou si on veut forcer un verrouillage manuel).
    func lockIfNeeded() {
        if Session.faceIDEnabled { locked = true }
    }

    /// Face ID (ou code de l'iPhone) avant de déverrouiller l'app.
    func unlock() async {
        guard locked, !unlocking else { return }
        guard Session.faceIDEnabled else {
            locked = false
            lockError = nil
            return
        }
        unlocking = true
        lockError = nil
        defer { unlocking = false }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lockError = "Face ID ou code indisponible sur cet appareil."
            return
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Déverrouiller Syntax pour accéder à tes conversations"
            )
            if success {
                lockError = nil
                withAnimation(.easeOut(duration: 0.2)) { locked = false }
                Haptics.play(.success)
            } else {
                lockError = "Déverrouillage annulé."
            }
        } catch {
            lockError = "Déverrouillage annulé."
        }
    }
}

@main
struct SyntaxApp: App {
    @StateObject private var app = AppModel()

    init() {
        // Valeurs par défaut enregistrées avant tout accès : les interrupteurs sont actifs au premier lancement.
        UserDefaults.standard.register(defaults: [
            Haptics.enabledKey: true,
            AppSettings.openLastChatKey: true,
            ToastCenter.enabledKey: true,
        ])
        // Migration visuelle : le jaune historique devient le rouge officiel de Syntax.
        if UserDefaults.standard.string(forKey: AppSettings.accentKey) == nil ||
            UserDefaults.standard.string(forKey: AppSettings.accentKey) == "yellow" {
            UserDefaults.standard.set(AccentChoice.red.rawValue, forKey: AppSettings.accentKey)
        }
        if UserDefaults.standard.string(forKey: AppSettings.styleKey) == nil ||
            UserDefaults.standard.string(forKey: AppSettings.styleKey) == "terminal" {
            UserDefaults.standard.set("classique", forKey: AppSettings.styleKey)
        }
        BundledFonts.register()
    }
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSizeRaw = TextSizeOption.system.rawValue

    private var appearance: AppearanceMode { AppearanceMode(rawValue: appearanceRaw) ?? .system }
    private var textSize: TextSizeOption { TextSizeOption(rawValue: textSizeRaw) ?? .system }

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(appearance.colorScheme)
                .tint(Term.accent)
                .dynamicTypeSize(textSize.range)
        }
    }
}

struct RootView: View {
    @ObservedObject var app: AppModel
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.accentKey) private var accentRaw = AccentChoice.red.rawValue

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            switch app.phase {
            case .loading:
                LoadingScreen()
                    .transition(.opacity)
            case .signedOut:
                AuthView(app: app)
            case .guest, .user:
                AppTabView(app: app).id(accentRaw)
            }
            if app.locked {
                LockView(app: app)
                    .transition(.opacity)
                    .zIndex(10)
            }
            if app.justAuthenticated {
                ConnectSuccessOverlay(app: app)
                    .transition(.opacity)
                    .zIndex(11)
            }
        }
        .animation(.easeOut(duration: 0.3), value: app.phase)
        .overlay { ToastOverlay().zIndex(5) }
        .onAppear { applyAppearance() }
        .onChange(of: appearanceRaw) { _ in applyAppearance() }
        .task { await app.bootstrap() }
    }

    /// Applique le mode clair / sombre / système à toutes les fenêtres (y compris les feuilles de réglages).
    private func applyAppearance() {
        let mode = AppearanceMode(rawValue: appearanceRaw) ?? .system
        let style: UIUserInterfaceStyle
        switch mode {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark: style = .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

/// Écran de verrouillage : demandé dès le lancement quand Face ID est activé.
struct LockView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Term.accent.opacity(0.18))
                        .frame(width: 96, height: 96)
                    Image(systemName: "faceid")
                        .font(.system(size: 44, weight: .light))
                        .foregroundColor(Term.accent)
                }

                VStack(spacing: 6) {
                    Text("Syntax est verrouillé")
                        .font(Term.mono(20))
                        .foregroundColor(Term.text)
                    Text("Utilise Face ID pour retrouver tes conversations.")
                        .font(Term.mono(13))
                        .foregroundColor(Term.muted)
                        .multilineTextAlignment(.center)
                }

                if app.unlocking {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.8).tint(Term.accent)
                        Text("Vérification Face ID…")
                            .font(Term.mono(12))
                            .foregroundColor(Term.muted)
                    }
                }

                if let error = app.lockError {
                    Text(error)
                        .font(Term.mono(12))
                        .foregroundColor(.orange)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Haptics.play(.navigation)
                    Task { await app.unlock() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "faceid")
                        Text("Déverrouiller")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle(enabled: !app.unlocking))
                .disabled(app.unlocking)
                .frame(maxWidth: 240)
            }
            .padding(32)
        }
        .task { await app.unlock() }
    }
}
