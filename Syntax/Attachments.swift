import SwiftUI
import PDFKit
import PhotosUI
import Vision
import AVFoundation
import UniformTypeIdentifiers

/// Un fichier joint, déjà lu en texte.
struct PendingFile: Identifiable {
    enum Kind { case text, image, video }

    let id = UUID()
    let name: String
    let content: String
    let truncated: Bool
    /// Miniature affichée dans la barre de saisie (images et vidéos).
    var thumbnail: UIImage? = nil
    var kind: Kind = .text
    /// Image en grand (visionneuse) et fichier de la vidéo (lecture).
    var image: UIImage? = nil
    var videoURL: URL? = nil
}

/// Vidéo choisie dans la photothèque, copiée dans un fichier temporaire.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

/// Pièces jointes : lecture des textes, du code et des PDF, et mise en forme dans le message.
/// Le texte du fichier est écrit dans le message : le modèle le lit, et il reste dans l'historique.
enum Attachments {
    static let maxChars = 12_000
    static let maxFiles = 5
    static let marker = "--- Fichier : "

    static let types: [UTType] = [.plainText, .text, .json, .pdf, .commaSeparatedText, .rtf, .sourceCode, .xml, .html]

    /// Lit un fichier : texte UTF-8 ou PDF. Renvoie nil si le fichier n'est pas du texte (image, binaire…).
    static func read(_ url: URL) -> PendingFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var raw: String?
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            raw = PDFDocument(url: url)?.string
        } else if ext == "rtf", let data = try? Data(contentsOf: url) {
            raw = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        } else if ["csv", "tsv", "txt", "json", "xml", "html", "md", "rtf"].contains(ext), let data = try? Data(contentsOf: url) {
            raw = String(data: data, encoding: .utf8)
        }
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return PendingFile(
            name: url.lastPathComponent,
            content: String(text.prefix(maxChars)),
            truncated: text.count > maxChars
        )
    }

    // MARK: - Images et vidéos

    /// Images : envoyées telles quelles au modèle (il les voit vraiment) ; vidéos : analysées sur l'appareil.
    static func readMedia(_ item: PhotosPickerItem, name: String) async -> PendingFile? {
        let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        if isVideo {
            guard let movie = try? await item.loadTransferable(type: PickedMovie.self) else { return nil }
            if let file = await readVideo(movie.url, name: name + ".mov") { return file }
            try? FileManager.default.removeItem(at: movie.url)
            return nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return nil }
        return await readImage(image, name: name + ".jpg")
    }

    static func readImage(_ original: UIImage, name: String) async -> PendingFile? {
        let image = normalized(original, maxSide: 1600)
        return PendingFile(
            name: name,
            content: "",
            truncated: false,
            thumbnail: normalized(image, maxSide: 200),
            kind: .image,
            image: image
        )
    }

    static func readVideo(_ url: URL, name: String) async -> PendingFile? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = max(0, CMTimeGetSeconds(duration))
        guard seconds.isFinite else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)

        var thumb: UIImage?
        var labels: [String] = []
        var seen = Set<String>()
        var texts: [String] = []
        let stops: [Double] = seconds < 1 ? [0] : [0, seconds / 2, max(0, seconds - 0.5)]
        for (i, t) in stops.enumerated() {
            let time = CMTime(seconds: t, preferredTimescale: 600)
            guard let cg = try? await generator.image(at: time).image else { continue }
            let frame = UIImage(cgImage: cg)
            if i == 0 { thumb = normalized(frame, maxSide: 200) }
            let a = await analyze(frame)
            if i == 0 { labels = a.labels }
            for line in a.text.components(separatedBy: "\n") where !line.isEmpty && seen.insert(line).inserted {
                texts.append(line)
            }
        }
        guard thumb != nil else { return nil }
        var lines = ["Vidéo jointe de \(Int(seconds.rounded())) s, analysée sur l'appareil à partir de quelques images (tu ne vois pas la vidéo elle-même)."]
        if !labels.isEmpty { lines.append("Éléments reconnus : " + labels.joined(separator: ", ") + ".") }
        lines.append(texts.isEmpty ? "Aucun texte lisible dans les images analysées." : "Texte lu dans la vidéo :\n" + texts.joined(separator: "\n"))
        let content = lines.joined(separator: "\n")
        return PendingFile(
            name: name,
            content: String(content.prefix(maxChars)),
            truncated: content.count > maxChars,
            thumbnail: thumb,
            kind: .video,
            videoURL: url
        )
    }

    /// Redessine l'image à l'endroit et la réduit (sert à l'analyse et aux miniatures).
    static func normalized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let ratio = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * ratio).rounded()), height: max(1, (size.height * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Reconnaissance de texte (OCR) et d'éléments, entièrement sur l'appareil.
    static func analyze(_ image: UIImage) async -> (text: String, labels: [String]) {
        guard let cg = image.cgImage else { return ("", []) }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let textRequest = VNRecognizeTextRequest()
                textRequest.recognitionLevel = .accurate
                textRequest.usesLanguageCorrection = true
                textRequest.automaticallyDetectsLanguage = true
                let classifyRequest = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                try? handler.perform([textRequest, classifyRequest])
                let text = (textRequest.results ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let labels = (classifyRequest.results ?? [])
                    .filter { $0.confidence > 0.35 }
                    .prefix(5)
                    .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
                continuation.resume(returning: (text, Array(labels)))
            }
        }
    }

    /// Icône d'une pièce jointe d'après son extension.
    static func icon(forName name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif", "webp": return "photo"
        case "mov", "mp4", "m4v": return "video"
        case "pdf": return "doc.richtext"
        default: return "doc.text"
        }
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

/// Images d'un message : octets locaux (juste envoyé) ou images rechargées depuis le serveur.
struct UserImagesView: View {
    let imageIDs: [String]
    let imageData: [Data]

    private var isEmpty: Bool { imageIDs.isEmpty && imageData.isEmpty }

    var body: some View {
        if isEmpty {
            EmptyView()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if !imageData.isEmpty {
                        ForEach(Array(imageData.enumerated()), id: \.offset) { _, data in
                            if let ui = UIImage(data: data) { ImageTile(image: ui) }
                        }
                    } else {
                        ForEach(imageIDs, id: \.self) { id in RemoteImageTile(id: id) }
                    }
                }
            }
        }
    }
}

struct ImageTile: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundColor(Term.muted)
            }
        }
        .frame(width: 120, height: 120)
        .background(Term.panelElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.border, lineWidth: 1))
    }
}

/// Image d'un ancien message, téléchargée depuis le serveur (clé et compte requis).
struct RemoteImageTile: View {
    let id: String
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        ImageTile(image: image)
            .task {
                if let hit = Self.cache.object(forKey: id as NSString) { image = hit; return }
                guard let req = try? API.request("GET", "api/images/" + id),
                      let (data, resp) = try? await URLSession.shared.data(for: req),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      let ui = UIImage(data: data) else { return }
                Self.cache.setObject(ui, forKey: id as NSString)
                image = ui
            }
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
                        Image(systemName: Attachments.icon(forName: name))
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
