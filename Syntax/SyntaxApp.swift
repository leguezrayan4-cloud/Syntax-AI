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

    init() {
        // Comme l'ancienne version : si Face ID est activé, l'app démarre verrouillée
        // et demande immédiatement Face ID avant de montrer les conversations.
        locked = Session.faceIDEnabled
    }

    func bootstrap() async {
        if Session.token == nil {
            phase = .signedOut
        } else {
            await refreshMe()
        }
    }

    func refreshMe() async {
        do {
            let info = try await API.send(MeInfo.self, "GET", "api/me")
            me = info
            phase = info.kind == "user" ? .user : .guest
        } catch {
            Session.token = nil
            me = nil
            phase = .signedOut
            authError = "Session expirée, reconnecte-toi."
        }
    }

    func auth(username: String, password: String, register: Bool) async {
        authError = nil
        do {
            let path = register ? "api/auth/register" : "api/auth/login"
            let reply = try await API.send(AuthReply.self, "POST", path,
                                           body: ["username": username, "password": password])
            Session.token = reply.token
            await refreshMe()
        } catch {
            authError = error.localizedDescription
        }
    }

    func continueAsGuest() async {
        authError = nil
        await refreshMe()
    }

    func logout() async {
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
                .dynamicTypeSize(textSize.range)
        }
    }
}

struct RootView: View {
    @ObservedObject var app: AppModel
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.accentKey) private var accentRaw = AccentChoice.yellow.rawValue
    @State private var introDone = false

    /// L'écran de démarrage reste affiché le temps du chargement (et au moins un instant).
    private var showIntro: Bool { app.phase == .loading || !introDone }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            if showIntro {
                LoadingScreen()
                    .transition(.opacity)
            } else {
                Group {
                    switch app.phase {
                    case .loading:
                        EmptyView()
                    case .signedOut:
                        AuthView(app: app)
                    case .guest, .user:
                        MainView(app: app).id(accentRaw)
                    }
                }
                .transition(.opacity)
            }
            if app.locked {
                LockView(app: app)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: showIntro)
        .overlay { ToastOverlay().zIndex(5) }
        .onAppear { applyAppearance() }
        .onChange(of: appearanceRaw) { _ in applyAppearance() }
        .task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            introDone = true
        }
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
