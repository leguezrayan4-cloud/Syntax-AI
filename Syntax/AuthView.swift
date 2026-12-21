import SwiftUI

struct AuthView: View {
    @ObservedObject var app: AppModel
    @State private var register = false
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var showGuestConfirm = false
    // Une fois confirmé, on ne redemande plus tant qu'aucun compte n'a été créé :
    // l'app continue alors automatiquement en invité à chaque fois que c'est demandé.
    @AppStorage("guestContinueConfirmed") private var guestConfirmed = false

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Image("SyntaxLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Bienvenue sur Syntax")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundColor(Term.text)
                    Text("Connecte-toi pour retrouver tes conversations.")
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundColor(Term.muted)
                }

                Picker("", selection: $register) {
                    Text("Connexion").tag(false)
                    Text("Créer un compte").tag(true)
                }
                .pickerStyle(.segmented)
                .tint(Term.accent)

                field("pseudo", text: $username, secure: false)
                field("mot de passe", text: $password, secure: true)

                if let err = app.authError {
                    Text("! " + err)
                        .font(Term.mono(13))
                        .foregroundColor(.red)
                }

                Button {
                    busy = true
                    Task {
                        await app.auth(username: username.trimmingCharacters(in: .whitespaces),
                                       password: password, register: register)
                        busy = false
                    }
                } label: {
                    Text(busy ? "…" : (register ? "Créer mon compte" : "Se connecter"))
                        .font(Term.mono(15))
                        .foregroundColor(Term.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Term.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(busy || username.isEmpty || password.isEmpty)

                Button {
                    if guestConfirmed {
                        Task { await app.continueAsGuest() }
                    } else {
                        showGuestConfirm = true
                    }
                } label: {
                    Text("Continuer en invité")
                        .font(Term.mono(14))
                        .foregroundColor(Term.muted)
                        .frame(maxWidth: .infinity)
                }

                Text("En invité, tes conversations restent sur le serveur, dans un espace séparé de celui des comptes.")
                    .font(Term.mono(11))
                    .foregroundColor(Term.muted)
            }
            .padding(24)
        }
        .alert("Continuer sans compte ?", isPresented: $showGuestConfirm) {
            Button("Annuler", role: .cancel) {}
            Button("Continuer en invité") {
                guestConfirmed = true
                Task { await app.continueAsGuest() }
            }
        } message: {
            Text("Sans compte, tu risques de perdre tes conversations si tu changes d'appareil ou si tu te déconnectes. Tu pourras créer un compte plus tard dans les réglages. Une fois confirmé, l'app ne reposera plus cette question.")
        }
    }

    private func field(_ label: String, text: Binding<String>, secure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Term.mono(12))
                .foregroundColor(Term.muted)
            Group {
                if secure {
                    SecureField("", text: text)
                } else {
                    TextField("", text: text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .font(Term.mono(15))
            .foregroundColor(Term.text)
            .padding(12)
            .background(Term.panel)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
        }
    }
}
