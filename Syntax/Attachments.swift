import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// Un fichier joint, déjà lu en texte.
struct PendingFile: Identifiable {
    let id = UUID()
    let name: String
    let content: String
    let truncated: Bool
}

/// Pièces jointes : lecture des textes, du code et des PDF, et mise en forme dans le message.
/// Le texte du fichier est écrit dans le message : le modèle le lit, et il reste dans l'historique.
enum Attachments {
    static let maxChars = 12_000
    static let maxFiles = 5
    static let marker = "--- Fichier : "

    static let types: [UTType] = [.plainText, .text, .json, .pdf, .commaSeparatedText, .sourceCode, .xml, .html]

    /// Lit un fichier : texte UTF-8 ou PDF. Renvoie nil si le fichier n'est pas du texte (image, binaire…).
    static func read(_ url: URL) -> PendingFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var raw: String?
        if url.pathExtension.lowercased() == "pdf" {
            raw = PDFDocument(url: url)?.string
        } else if let data = try? Data(contentsOf: url) {
            raw = String(data: data, encoding: .utf8)
        }
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return PendingFile(
            name: url.lastPathComponent,
            content: String(text.prefix(maxChars)),
            truncated: text.count > maxChars
        )
    }

    static func block(_ f: PendingFile) -> String {
        marker + f.name + " ---\n```\n" + f.content + (f.truncated ? "\n[… fichier tronqué]" : "") + "\n```"
    }

    /// Texte final du message : le texte tapé, puis les fichiers.
    static func compose(text: String, files: [PendingFile]) -> String {
        guard !files.isEmpty else { return text }
        let body = text.isEmpty ? "Voici les fichiers joints." : text
        return body + "\n\n" + files.map(block).joined(separator: "\n\n")
    }

    /// Sépare le texte tapé des noms de fichiers, pour l'affichage.
    static func parse(_ text: String) -> (body: String, files: [String]) {
        var bodyLines: [String] = []
        var names: [String] = []
        var inFiles = false
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix(marker) && line.hasSuffix(" ---") {
                inFiles = true
                names.append(String(line.dropFirst(marker.count).dropLast(4)))
            } else if !inFiles {
                bodyLines.append(line)
            }
        }
        let body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (body, names)
    }
}

/// Noms des fichiers joints, affichés sous la bulle.
struct AttachmentChips: View {
    let names: [String]

    var body: some View {
        if names.isEmpty {
            EmptyView()
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .trailing, spacing: 6) {
                ForEach(names, id: \.self) { name in
                    HStack(spacing: 5) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 10, weight: .semibold))
                        Text(name)
                            .font(Term.mono(11))
                            .lineLimit(1)
                    }
                    .foregroundColor(Term.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Term.panelElevated))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Term.border, lineWidth: 1))
                }
            }
        }
    }
}
