import SwiftUI
import UIKit

// MARK: - Composants natifs générés par Syntax

private struct SyntaxComponent: Decodable {
    struct Field: Decodable, Identifiable {
        let id: String
        let label: String
        let type: String
        let required: Bool?
        let options: [String]?
        let correctAnswer: String?
        let explanation: String?
    }
    struct Action: Decodable, Identifiable { let id: String; let label: String }
    let kind: String
    let title: String?
    let description: String?
    let fields: [Field]?
    let columns: [String]?
    let rows: [[String]]?
    let actions: [Action]?
    let labels: [String]?
    let values: [Double]?
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case kind, type, title, description, fields, columns, rows, actions, labels, values
        case imageURL, image_url, imageUrl, url
    }

    init(
        kind: String,
        title: String? = nil,
        description: String? = nil,
        fields: [Field]? = nil,
        columns: [String]? = nil,
        rows: [[String]]? = nil,
        actions: [Action]? = nil,
        labels: [String]? = nil,
        values: [Double]? = nil,
        imageURL: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.description = description
        self.fields = fields
        self.columns = columns
        self.rows = rows
        self.actions = actions
        self.labels = labels
        self.values = values
        self.imageURL = imageURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let img = (try? c.decodeIfPresent(String.self, forKey: .imageURL))
            ?? (try? c.decodeIfPresent(String.self, forKey: .image_url))
            ?? (try? c.decodeIfPresent(String.self, forKey: .imageUrl))
            ?? (try? c.decodeIfPresent(String.self, forKey: .url))
        let k = (try? c.decodeIfPresent(String.self, forKey: .kind))
            ?? (try? c.decodeIfPresent(String.self, forKey: .type))
            ?? ((img?.isEmpty == false) ? "image" : "")
        self.kind = k
        self.title = try? c.decodeIfPresent(String.self, forKey: .title)
        self.description = try? c.decodeIfPresent(String.self, forKey: .description)
        self.fields = try? c.decodeIfPresent([Field].self, forKey: .fields)
        self.columns = try? c.decodeIfPresent([String].self, forKey: .columns)
        self.rows = try? c.decodeIfPresent([[String]].self, forKey: .rows)
        self.actions = try? c.decodeIfPresent([Action].self, forKey: .actions)
        self.labels = try? c.decodeIfPresent([String].self, forKey: .labels)
        self.values = try? c.decodeIfPresent([Double].self, forKey: .values)
        self.imageURL = img
    }
}

struct SyntaxInteractiveBlock: View {
    let source: String
    @State private var component: SyntaxComponent?
    @State private var answers: [String: String] = [:]
    @State private var multiAnswers: [String: Set<String>] = [:]
    @State private var submitted = false
    @State private var selectedAction: String?
    @State private var showCopied = false

    private var title: String { component?.title ?? "Interaction" }
    private var accent: Color { Term.accent }

    var body: some View {
        Group {
            if let component {
                VStack(alignment: .leading, spacing: 14) {
                    header(component)
                    switch component.kind {
                    case "questionnaire", "quiz": questionnaire(component)
                    case "actions": actions(component)
                    case "table": table(component)
                    case "chart": chart(component)
                    case "image": image(component)
                    default: unsupported
                    }
                }
                .padding(16)
                .background(Term.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Term.border.opacity(0.8), lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 5)
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: submitted)
            } else if source.lowercased().contains("image") || source.lowercased().contains("pollinations") {
                ImageGenerationPlaceholder(label: "Création de l’image…")
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundColor(Term.accent)
                    Text("Ce composant interactif est invalide ou incomplet.").font(.system(size: 13)).foregroundColor(Term.muted)
                }
                .padding(14).background(Term.panel, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .onAppear(perform: decode)
        .onChange(of: source) { _ in decode() }
    }

    private func header(_ value: SyntaxComponent) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: icon(for: value.kind)).foregroundColor(accent)
                Text(label(for: value.kind).uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1.1).foregroundColor(Term.muted)
                Spacer()
                if value.kind == "quiz" { Text("QUIZ").font(.system(size: 9, weight: .bold)).foregroundColor(accent).padding(.horizontal, 8).padding(.vertical, 4).background(accent.opacity(0.12), in: Capsule()) }
            }
            Text(value.title ?? "Interaction")
                .font(.system(size: 19, weight: .bold, design: .rounded)).foregroundColor(Term.text)
            if let description = value.description, !description.isEmpty {
                Text(description).font(.system(size: 13)).foregroundColor(Term.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func questionnaire(_ value: SyntaxComponent) -> some View {
        let fields = value.fields ?? []
        VStack(alignment: .leading, spacing: 15) {
            ForEach(fields) { field in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Text(field.label).font(.system(size: 14, weight: .semibold)).foregroundColor(Term.text)
                        if field.required != false { Text("*").foregroundColor(accent) }
                    }
                    switch field.type {
                    case "single_choice":
                        VStack(spacing: 7) {
                            ForEach(field.options ?? [], id: \.self) { option in
                                choiceRow(option, selected: answers[field.id] == option) {
                                    answers[field.id] = option
                                }
                            }
                        }
                    case "multiple_choice":
                        VStack(spacing: 7) {
                            ForEach(field.options ?? [], id: \.self) { option in
                                choiceRow(option, selected: multiAnswers[field.id, default: []].contains(option), multiple: true) {
                                    if multiAnswers[field.id, default: []].contains(option) { multiAnswers[field.id]?.remove(option) }
                                    else { multiAnswers[field.id, default: []].insert(option) }
                                }
                            }
                        }
                    case "boolean":
                        HStack(spacing: 8) {
                            choiceRow("Oui", selected: answers[field.id] == "Oui") { answers[field.id] = "Oui" }
                            choiceRow("Non", selected: answers[field.id] == "Non") { answers[field.id] = "Non" }
                        }
                    default:
                        TextField(field.type == "number" ? "Saisir un nombre" : "Ta réponse", text: Binding(
                            get: { answers[field.id, default: ""] }, set: { answers[field.id] = $0 }
                        ))
                        .keyboardType(field.type == "number" ? .decimalPad : .default)
                        .font(.system(size: 14)).padding(12)
                        .background(Term.background, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Term.border, lineWidth: 1))
                    }
                }
            }
            if value.kind == "quiz", submitted { quizResult(fields) }
            Button(action: submit) {
                HStack(spacing: 8) {
                    Image(systemName: submitted ? "checkmark.circle.fill" : "paperplane.fill")
                    Text(submitted ? (value.kind == "quiz" ? "Quiz terminé" : "Réponses enregistrées") : "Envoyer les réponses")
                }
                .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain).disabled(submitted || !canSubmit(fields))
            if showCopied { Text("Réponses copiées. Tu peux les coller dans la conversation.").font(.system(size: 11)).foregroundColor(Term.ok) }
        }
    }

    private func choiceRow(_ text: String, selected: Bool, multiple: Bool = false, action: @escaping () -> Void) -> some View {
        Button { Haptics.play(.navigation); withAnimation(.easeInOut(duration: 0.18), action) } label: {
            HStack(spacing: 9) {
                Image(systemName: selected ? (multiple ? "checkmark.square.fill" : "largecircle.fill.circle") : (multiple ? "square" : "circle"))
                    .foregroundColor(selected ? accent : Term.muted)
                Text(text).font(.system(size: 13)).foregroundColor(Term.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 10)
            .background(selected ? accent.opacity(0.10) : Term.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? accent.opacity(0.55) : Term.border.opacity(0.7), lineWidth: 1))
        }.buttonStyle(.plain)
    }

    private func canSubmit(_ fields: [SyntaxComponent.Field]) -> Bool {
        fields.allSatisfy { field in
            guard field.required != false else { return true }
            if field.type == "multiple_choice" { return !(multiAnswers[field.id] ?? []).isEmpty }
            return !(answers[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func submit() {
        guard let component else { return }
        submitted = true
        var lines = ["Réponses au composant « \(component.title ?? "Interaction") » :"]
        for field in component.fields ?? [] {
            let answer = field.type == "multiple_choice" ? (multiAnswers[field.id] ?? []).sorted().joined(separator: ", ") : (answers[field.id] ?? "Non renseigné")
            lines.append("• \(field.label) : \(answer.isEmpty ? "Non renseigné" : answer)")
        }
        if component.kind == "quiz" {
            let score = (component.fields ?? []).filter { field in
                guard let correct = field.correctAnswer else { return false }
                if field.type == "multiple_choice" { return (multiAnswers[field.id] ?? []).sorted() == correct.split(separator: "|").map(String.init).sorted() }
                return answers[field.id] == correct
            }.count
            lines.append("Score : \(score)/\((component.fields ?? []).count)")
        }
        let response = lines.joined(separator: "\n")
        UIPasteboard.general.string = response
        NotificationCenter.default.post(name: .syntaxInteractiveSubmit, object: response)
        Haptics.play(.success)
        showCopied = true
    }

    @ViewBuilder private func quizResult(_ fields: [SyntaxComponent.Field]) -> some View {
        let score = fields.filter { field in
            guard let correct = field.correctAnswer else { return false }
            if field.type == "multiple_choice" { return (multiAnswers[field.id] ?? []).sorted() == correct.split(separator: "|").map(String.init).sorted() }
            return answers[field.id] == correct
        }.count
        VStack(alignment: .leading, spacing: 8) {
            Text("Ton score : \(score) / \(fields.count)").font(.system(size: 17, weight: .bold)).foregroundColor(Term.text)
            ForEach(fields) { field in
                if let explanation = field.explanation {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(field.label).font(.system(size: 12, weight: .semibold)).foregroundColor(Term.text)
                        Text(explanation).font(.system(size: 12)).foregroundColor(Term.muted)
                    }.padding(9).frame(maxWidth: .infinity, alignment: .leading).background(Term.background, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }.padding(12).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func actions(_ value: SyntaxComponent) -> some View {
        VStack(spacing: 8) {
            ForEach(value.actions ?? []) { action in
                Button { selectedAction = action.id; UIPasteboard.general.string = action.label; NotificationCenter.default.post(name: .syntaxInteractiveSubmit, object: "Mon choix : \(action.label)"); showCopied = true; Haptics.play(.success) } label: {
                    HStack { Text(action.label).font(.system(size: 14, weight: .semibold)); Spacer(); Image(systemName: selectedAction == action.id ? "checkmark.circle.fill" : "arrow.up.right.circle") }
                        .foregroundColor(selectedAction == action.id ? accent : Term.text).padding(13)
                        .background(selectedAction == action.id ? accent.opacity(0.10) : Term.background, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Term.border, lineWidth: 1))
                }.buttonStyle(.plain)
            }
            if showCopied { Text("Choix copié : colle-le dans la conversation pour continuer.").font(.system(size: 11)).foregroundColor(Term.ok) }
        }
    }

    @ViewBuilder private func table(_ value: SyntaxComponent) -> some View {
        let columns = value.columns ?? []
        let rows = value.rows ?? []
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { ForEach(Array(columns.enumerated()), id: \.offset) { _, item in cell(item, header: true).frame(minWidth: 105, alignment: .leading) } }
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 0) { ForEach(Array(row.enumerated()), id: \.offset) { _, item in cell(item, header: false).frame(minWidth: 105, alignment: .leading) } }
                        .background(index.isMultiple(of: 2) ? Term.background : Color.clear)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func cell(_ text: String, header: Bool) -> some View {
        Text(text).font(.system(size: 12, weight: header ? .bold : .regular)).foregroundColor(header ? accent : Term.text)
            .padding(.horizontal, 10).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(header ? accent.opacity(0.10) : Color.clear)
            .overlay(alignment: .bottom) { Rectangle().fill(Term.border.opacity(0.6)).frame(height: 0.5) }
    }

    @ViewBuilder private func chart(_ value: SyntaxComponent) -> some View {
        let labels = value.labels ?? []
        let values = value.values ?? []
        let maximum = max(values.map(abs).max() ?? 1, 1)
        VStack(spacing: 11) {
            ForEach(Array(zip(labels, values).enumerated()), id: \.offset) { _, pair in
                HStack(spacing: 9) {
                    Text(pair.0).font(.system(size: 11)).foregroundColor(Term.muted).frame(width: 76, alignment: .trailing).lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Term.background)
                            Capsule().fill(LinearGradient(colors: [accent, accent.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, geo.size.width * CGFloat(abs(pair.1) / maximum)))
                        }
                    }.frame(height: 13)
                    Text(pair.1.formatted(.number.precision(.fractionLength(0...2)))).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(Term.text).frame(width: 48, alignment: .trailing)
                }
            }
        }.padding(.vertical, 4)
    }

    @ViewBuilder private func image(_ value: SyntaxComponent) -> some View {
        if let raw = value.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: raw) ?? raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:)),
           url.scheme == "https" {
            GeneratedImageView(url: url, caption: value.description)
        } else {
            unsupported
        }
    }

    private var unsupported: some View { Text("Ce type de composant n'est pas pris en charge.").font(.system(size: 12)).foregroundColor(Term.muted) }
    private func icon(for kind: String) -> String { ["questionnaire":"list.clipboard", "quiz":"checkmark.seal", "actions":"hand.tap", "table":"tablecells", "chart":"chart.bar", "image":"photo" ][kind] ?? "square.grid.2x2" }
    private func label(for kind: String) -> String { ["questionnaire":"Questionnaire", "quiz":"Quiz interactif", "actions":"Choix", "table":"Tableau", "chart":"Graphique", "image":"Image" ][kind] ?? "Composant" }
    private func decode() {
        var cleaned = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines)
            if lines.count >= 2 {
                cleaned = lines.dropFirst().dropLast(lines.last?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true ? 1 : 0).joined(separator: "\n")
            }
        }
        // Extrait le bloc JSON même si du texte parasite l'entoure.
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            cleaned = String(cleaned[start...end])
        }
        // Supprime les virgules finales invalides avant } ou ].
        cleaned = cleaned.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)

        if let data = cleaned.data(using: .utf8) {
            let payload: Data
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let nested = object["component"],
               let nestedData = try? JSONSerialization.data(withJSONObject: nested) {
                payload = nestedData
            } else {
                payload = data
            }
            if let decoded = try? JSONDecoder().decode(SyntaxComponent.self, from: payload), !decoded.kind.isEmpty {
                component = decoded
                return
            }
        }

        // Repli ultime pour un bloc image mal formé : récupère la première URL HTTPS.
        if let range = source.range(of: "https://[^\\s\"')\\]]+", options: .regularExpression) {
            let urlStr = String(source[range])
            if urlStr.contains("pollinations.ai") || urlStr.lowercased().contains("image") || urlStr.lowercased().hasSuffix(".png") || urlStr.lowercased().hasSuffix(".jpg") || urlStr.lowercased().hasSuffix(".webp") {
                component = SyntaxComponent(kind: "image", title: "Image générée", imageURL: urlStr)
            }
        }
    }
}



/// Animation de génération d'image façon Gemini / ChatGPT : halo aurore en mouvement,
/// reflet diagonal doux et pulsation d'étoiles pendant le chargement.
struct ImageGenerationPlaceholder: View {
    var label: String = "Création de l’image…"

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let dx1 = sin(t * 0.7) * 65
            let dy1 = cos(t * 0.6) * 42
            let dx2 = cos(t * 0.55) * 70
            let dy2 = sin(t * 0.65) * 48
            let sweep = (t.truncatingRemainder(dividingBy: 2.2) / 2.2) * 2.2 - 0.6
            let pulse = 0.86 + 0.14 * sin(t * 2.6)

            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Term.background)

                // Halos aurore mouvants
                Circle()
                    .fill(Term.accent.opacity(0.42))
                    .frame(width: 190, height: 190)
                    .blur(radius: 48)
                    .offset(x: dx1 - 40, y: dy1 - 24)

                Circle()
                    .fill(Color(red: 0.45, green: 0.36, blue: 0.78).opacity(0.36))
                    .frame(width: 180, height: 180)
                    .blur(radius: 50)
                    .offset(x: dx2 + 45, y: dy2 + 28)

                Circle()
                    .fill(Term.ok.opacity(0.24))
                    .frame(width: 140, height: 140)
                    .blur(radius: 44)
                    .offset(x: -dx1 * 0.6, y: dy2 * 0.5)

                // Reflet diagonal doux
                GeometryReader { geo in
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .white.opacity(0.16), location: 0.5),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: geo.size.width * 0.7)
                    .offset(x: geo.size.width * sweep)
                }
                .allowsHitTesting(false)

                // Centre animé
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Term.panel.opacity(0.65))
                            .frame(width: 52, height: 52)
                            .overlay(Circle().strokeBorder(Term.border.opacity(0.7), lineWidth: 1))
                            .scaleEffect(pulse)

                        Image(systemName: "sparkles")
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Term.accent)
                            .scaleEffect(pulse)
                    }

                    Text(label)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Term.text.opacity(0.88))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Term.border.opacity(0.8), lineWidth: 1)
            )
        }
    }
}

/// Cache disque persistant pour ne jamais re-télécharger ou régénérer une image déjà affichée.
enum GeneratedImageCache {
    private static let memory = NSCache<NSString, UIImage>()
    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("SyntaxGeneratedImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static func fileURL(for key: String) -> URL {
        let safe = Data(key.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
            .prefix(80)
        return folder.appendingPathComponent(String(safe) + ".img")
    }

    static func image(for url: URL) -> UIImage? {
        let key = url.absoluteString as NSString
        if let hit = memory.object(forKey: key) { return hit }
        let file = fileURL(for: url.absoluteString)
        guard let data = try? Data(contentsOf: file), let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: key)
        return img
    }

    static func store(_ data: Data, image: UIImage, for url: URL) {
        memory.setObject(image, forKey: url.absoluteString as NSString)
        try? data.write(to: fileURL(for: url.absoluteString), options: .atomic)
    }
}

struct GeneratedImageView: View {
    let url: URL
    let caption: String?
    @State private var loadedImage: UIImage?
    @State private var failed = false
    @State private var revealed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .blur(radius: revealed ? 0 : 14)
                    .scaleEffect(revealed ? 1 : 1.03)
                    .opacity(revealed ? 1 : 0.4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Term.border.opacity(0.5), lineWidth: 1)
                    )
            } else if failed {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.title2)
                        .foregroundStyle(Term.muted)
                    Text("Chargement interrompu")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Term.muted)
                    Button("Réessayer") {
                        failed = false
                        revealed = false
                        attempt += 1
                    }
                    .buttonStyle(ActionChipButtonStyle(active: true))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Term.background))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Term.border, lineWidth: 1))
            } else {
                ImageGenerationPlaceholder(label: caption?.isEmpty == false ? caption! : "Création de l’image…")
            }
        }
        .task(id: "\(url.absoluteString)-\(attempt)") {
            await load()
        }
    }

    private func load() async {
        if let cached = GeneratedImageCache.image(for: url) {
            loadedImage = cached
            revealed = true
            return
        }
        failed = false
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let img = UIImage(data: data) else {
                failed = true
                return
            }
            GeneratedImageCache.store(data, image: img, for: url)
            loadedImage = img
            withAnimation(.easeOut(duration: 0.55)) { revealed = true }
        } catch {
            failed = true
        }
    }
}

extension Notification.Name {
    static let syntaxInteractiveSubmit = Notification.Name("SyntaxInteractiveSubmit")
}
