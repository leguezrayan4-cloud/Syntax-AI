import SwiftUI

/// « Rechercher dans le chat » : un panneau centré, comme Ctrl+F. Un tap sur un résultat saute au message.
struct ChatSearchPanel: View {
    let messages: [Message]
    let onPick: (UUID) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    private var results: [Message] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return messages.filter { !$0.text.isEmpty && $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("$ rechercher")
                        .font(Term.mono(14))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button { onClose() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Term.muted)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(Term.muted)
                    TextField("un mot…", text: $query)
                        .focused($focused)
                        .font(Term.mono(14))
                        .foregroundColor(Term.text)
                        .submitLabel(.search)
                }
                .padding(10)
                .background(Term.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Term.border, lineWidth: 1))

                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(results.isEmpty ? "aucun résultat" : "\(results.count) résultat\(results.count > 1 ? "s" : "")")
                        .font(Term.mono(11))
                        .foregroundColor(Term.muted)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(results.prefix(40)) { msg in
                            Button { onPick(msg.id) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(msg.role == "user" ? "toi" : "syntax")
                                        .font(Term.mono(10))
                                        .foregroundColor(msg.role == "user" ? Term.accent : Term.ok)
                                    Text(snippet(msg.text))
                                        .font(Term.mono(12))
                                        .foregroundColor(Term.text)
                                        .lineLimit(2)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Term.panelElevated))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Term.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
            .padding(16)
            .background(Term.panel)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Term.accent.opacity(0.5), lineWidth: 1))
            .padding(.horizontal, 20)
        }
        .onAppear { focused = true }
    }

    /// Un extrait du message autour du mot trouvé.
    private func snippet(_ text: String) -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = text.range(of: q, options: .caseInsensitive) else {
            return String(text.prefix(120))
        }
        let start = text.index(range.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "… " : "") + String(text[start..<end]) + (end < text.endIndex ? " …" : "")
    }
}
