import SwiftUI

/// Instructions personnalisées : ce que Syntax doit savoir sur toi et comment il doit répondre.
/// Ce texte est écrit par toi et ajouté à chaque conversation (contrairement à la mémoire, que Syntax écrit).
struct InstructionsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var about = ""
    @State private var style = ""
    @State private var enabled = true
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case about, style }
    private let limit = 1500

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Instructions personnalisées", systemImage: "slider.horizontal.3")
                        .font(Term.mono(18))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") {
                        Haptics.play(.navigation)
                        focus = nil
                        Task { await saveAndClose() }
                    }
                    .font(Term.mono(14))
                    .foregroundColor(Term.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Term.accentSoft)
                    .clipShape(Capsule())
                    .disabled(saving)
                }
                Text("Ces instructions sont envoyées à Syntax dans chaque conversation. Elles passent avant son style habituel.")
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: $enabled) {
                    Text("Activées")
                        .font(Term.mono(13))
                        .foregroundColor(Term.text)
                }
                .tint(Term.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Term.panel)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Term.border, lineWidth: 1))

                if let error {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                        Text(error).font(Term.mono(12)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(.orange)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.1)))
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        editor(
                            title: "Ce que Syntax doit savoir sur toi",
                            placeholder: "Ex. : Je m'appelle Lucas, je suis étudiant en informatique et je code surtout en Swift.",
                            text: $about,
                            field: .about
                        )
                        editor(
                            title: "Comment Syntax doit te répondre",
                            placeholder: "Ex. : Réponses courtes, pas d'emojis, toujours un exemple de code quand c'est utile.",
                            text: $style,
                            field: .style
                        )
                    }
                    .padding(.bottom, 12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(16)
        }
        .task { await load() }
    }

    private func editor(title: String, placeholder: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title.uppercased())
                    .font(Term.mono(10))
                    .foregroundColor(Term.muted)
                Spacer()
                Text("\(text.wrappedValue.count)/\(limit)")
                    .font(Term.mono(10))
                    .foregroundColor(text.wrappedValue.count >= limit ? Term.danger : Term.muted)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: text)
                    .focused($focus, equals: field)
                    .font(Term.mono(13))
                    .foregroundColor(Term.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 130)
                    .padding(6)
                    .onChange(of: text.wrappedValue) { value in
                        if value.count > limit { text.wrappedValue = String(value.prefix(limit)) }
                    }
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(Term.mono(13))
                        .foregroundColor(Term.muted.opacity(0.7))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(Term.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(focus == field ? Term.accent.opacity(0.6) : Term.border, lineWidth: 1))
        }
    }

    private func load() async {
        do {
            let i = try await API.send(InstructionsReply.self, "GET", "api/instructions").instructions
            about = i.about
            style = i.style
            enabled = i.enabled
            loaded = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Enregistre puis ferme. Si le chargement a échoué, on ferme sans rien écraser.
    private func saveAndClose() async {
        guard loaded else { dismiss(); return }
        saving = true
        defer { saving = false }
        do {
            _ = try await API.send(InstructionsReply.self, "PUT", "api/instructions",
                                   body: ["about": about, "style": style, "enabled": enabled])
            ToastCenter.shared.show(.success, "Instructions enregistrées")
            Haptics.play(.success)
            dismiss()
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }
}
