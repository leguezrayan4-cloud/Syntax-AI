import SwiftUI

struct AuthView: View {
    @ObservedObject var app: AppModel
    @State private var register = false
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var showGuestConfirm = false
    @State private var appeared = false
    @AppStorage("guestContinueConfirmed") private var guestConfirmed = false

    private var canSubmit: Bool {
        !busy && !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image("SyntaxLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Term.border, lineWidth: 1)
                            )

                        Text("Syntax")
                            .font(Term.display(34))
                            .foregroundStyle(Term.text)

                        Text("Connecte-toi pour retrouver tes conversations, tes notes et tes rappels.")
                            .font(.subheadline)
                            .foregroundStyle(Term.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(spacing: 18) {
                        // Sélecteur éditorial animé
                        HStack(spacing: 6) {
                            modePill("Connexion", selected: !register) {
                                withAnimation(Motion.crisp) { register = false }
                            }
                            modePill("Créer un compte", selected: register) {
                                withAnimation(Motion.crisp) { register = true }
                            }
                        }
                        .padding(4)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Term.background)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Term.border, lineWidth: 1)
                        )

                        field("Pseudo", placeholder: "Ton identifiant", text: $username, secure: false)
                        field("Mot de passe", placeholder: "••••••••", text: $password, secure: true)

                        if let err = app.authError {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                Text(err)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Term.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        Button {
                            busy = true
                            Task {
                                await app.auth(
                                    username: username.trimmingCharacters(in: .whitespaces),
                                    password: password,
                                    register: register
                                )
                                busy = false
                            }
                        } label: {
                            Text(busy ? "Connexion…" : (register ? "Créer mon compte" : "Se connecter"))
                        }
                        .buttonStyle(AccentButtonStyle(enabled: canSubmit))
                        .disabled(!canSubmit)
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Term.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Term.border, lineWidth: 1)
                    )

                    VStack(spacing: 10) {
                        Button {
                            if guestConfirmed {
                                Task { await app.continueAsGuest() }
                            } else {
                                showGuestConfirm = true
                            }
                        } label: {
                            Text("Continuer en invité")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Term.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)

                        Text("En mode invité, tes conversations restent dans un espace séparé de celui des comptes.")
                            .font(.caption2)
                            .foregroundStyle(Term.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)
                .animation(Motion.gentle, value: appeared)
            }
        }
        .onAppear { appeared = true }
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

    private func modePill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(selected ? .white : Term.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Term.accent : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, secure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Term.muted)
                .textCase(.uppercase)

            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(Term.text)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Term.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Term.border, lineWidth: 1)
            )
        }
    }
}
