import SwiftUI

struct SyntaxInteractivePayload: Decodable {
    struct Field: Decodable, Identifiable {
        var id: String
        var label: String
        var type: String
        var required: Bool?
        var options: [String]?
        var correctAnswer: String?
        var explanation: String?
    }
    struct Action: Decodable, Identifiable { var id: String; var label: String }
    var kind: String
    var title: String
    var description: String?
    var imageURL: String?
    var fields: [Field]?
    var columns: [String]?
    var rows: [[String]]?
    var actions: [Action]?
    var labels: [String]?
    var values: [Double]?
}

/// Détecte le bloc structuré produit par SyntaxServer. Le JSON est décodé avant
/// affichage : aucun HTML, script ou code arbitraire n'est exécuté.
struct SyntaxInteractiveBlock {
    let payload: SyntaxInteractivePayload
    let visibleText: String
    init?(text: String) {
        let pattern = "```syntax-ui\\s*([\\s\\S]*?)```"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let jsonRange = Range(match.range(at: 1), in: text),
              let fullRange = Range(match.range, in: text),
              let data = String(text[jsonRange]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let normalizedData = Self.componentData(from: object),
              let payload = try? JSONDecoder().decode(SyntaxInteractivePayload.self, from: normalizedData) else { return nil }
        self.payload = payload
        self.visibleText = text.replacingCharacters(in: fullRange, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func componentData(from object: Any) -> Data? {
        // Accepte le format canonique et les variantes enveloppées {"component": {...}}
        // ou {"result": {"component": {...}}} émises par certains modèles.
        var value = object
        for _ in 0..<3 {
            guard let dictionary = value as? [String: Any] else { break }
            if dictionary["kind"] != nil { return try? JSONSerialization.data(withJSONObject: dictionary) }
            if let nested = dictionary["component"] { value = nested; continue }
            if let nested = dictionary["result"] { value = nested; continue }
            break
        }
        return nil
    }
}

struct SyntaxInteractiveView: View {
    let payload: SyntaxInteractivePayload
    let onSubmit: (String) -> Void
    @State private var values: [String: String] = [:]
    @State private var multiple: [String: Set<String>] = [:]
    @State private var submitted = false
    @State private var quizScore: (correct: Int, total: Int)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundColor(Term.accent)
                Text(payload.title).font(Term.mono(15).weight(.bold)).foregroundColor(Term.text)
            }
            if let description = payload.description, !description.isEmpty {
                Text(description).font(Term.mono(12)).foregroundColor(Term.muted)
            }
            if let score = quizScore {
                Text("Résultat : \(score.correct)/\(score.total)")
                    .font(Term.mono(13).weight(.bold)).foregroundColor(Term.accent)
                ForEach((payload.fields ?? []).filter { $0.correctAnswer != nil }) { field in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(field.label + " — " + (isCorrect(field) ? "Bonne réponse" : "À revoir"))
                            .font(Term.mono(11).weight(.semibold)).foregroundColor(Term.text)
                        Text("Réponse : \(field.correctAnswer ?? "")" + (field.explanation.map { " · " + $0 } ?? ""))
                            .font(Term.mono(10)).foregroundColor(Term.muted)
                    }
                }
            }
            switch payload.kind {
            case "questionnaire", "quiz": fieldsView
            case "actions": actionsView
            case "image": imageView
            case "table": tableView
            case "chart": chartView
            default: Text("Composant interactif non pris en charge.").foregroundColor(Term.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Term.panel)
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Term.accent.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var icon: String {
        switch payload.kind { case "quiz": return "checkmark.circle"; case "table": return "tablecells"; case "chart": return "chart.bar"; case "image": return "photo"; case "actions": return "hand.tap"; default: return "list.clipboard" }
    }

    @ViewBuilder private var fieldsView: some View {
        ForEach(payload.fields ?? []) { field in
            VStack(alignment: .leading, spacing: 7) {
                Text(field.label).font(Term.mono(12).weight(.semibold)).foregroundColor(Term.text)
                switch field.type {
                case "single_choice":
                    ForEach(field.options ?? [], id: \.self) { option in
                        Button { values[field.id] = option } label: {
                            HStack { Image(systemName: values[field.id] == option ? "largecircle.fill.circle" : "circle"); Text(option); Spacer() }
                                .font(Term.mono(12)).foregroundColor(Term.text).padding(9)
                                .background(values[field.id] == option ? Term.accent.opacity(0.14) : Term.background)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                    }
                case "multiple_choice":
                    ForEach(field.options ?? [], id: \.self) { option in
                        Button {
                            var selected = multiple[field.id] ?? []
                            if selected.contains(option) { selected.remove(option) } else { selected.insert(option) }
                            multiple[field.id] = selected
                        } label: {
                            HStack { Image(systemName: (multiple[field.id] ?? []).contains(option) ? "checkmark.square.fill" : "square"); Text(option); Spacer() }
                                .font(Term.mono(12)).foregroundColor(Term.text).padding(8)
                        }.buttonStyle(.plain)
                    }
                case "boolean":
                    Picker(field.label, selection: Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 })) {
                        Text("Choisir…").tag(""); Text("Oui").tag("Oui"); Text("Non").tag("Non")
                    }.pickerStyle(.segmented)
                default:
                    TextField(field.type == "number" ? "Saisir un nombre" : "Ta réponse…", text: Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 }))
                        .keyboardType(field.type == "number" ? .decimalPad : .default)
                        .font(Term.mono(13)).padding(10).background(Term.background).clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        Button { submit() } label: {
            Label(submitted ? "Réponse envoyée" : "Envoyer les réponses", systemImage: submitted ? "checkmark" : "paperplane.fill")
                .font(Term.mono(12).weight(.bold)).frame(maxWidth: .infinity).padding(11)
                .background(Term.accent).foregroundColor(Term.background).clipShape(RoundedRectangle(cornerRadius: 7))
        }.disabled(submitted || !(payload.fields ?? []).allSatisfy { field in field.required == false || !(values[field.id] ?? "").isEmpty || !(multiple[field.id] ?? []).isEmpty })
    }

    private func isCorrect(_ field: SyntaxInteractivePayload.Field) -> Bool {
        guard let answer = field.correctAnswer else { return false }
        if field.type == "multiple_choice" {
            let expected = Set(answer.split(separator: "|").map(String.init))
            return (multiple[field.id] ?? []) == expected
        }
        return values[field.id] == answer
    }

    private func submit() {
        var result: [String: Any] = [:]
        for field in payload.fields ?? [] {
            if field.type == "multiple_choice" { result[field.label] = Array(multiple[field.id] ?? []).sorted() }
            else { result[field.label] = values[field.id] ?? "" }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), let json = String(data: data, encoding: .utf8) else { return }
        if payload.kind == "quiz" {
            let scored = (payload.fields ?? []).filter { $0.correctAnswer != nil }
            if !scored.isEmpty {
                let correct = scored.filter { isCorrect($0) }.count
                quizScore = (correct, scored.count)
            }
        }
        submitted = true
        onSubmit("Voici mes réponses au composant « \(payload.title) » : \(json). Analyse-les et poursuis.")
    }

    private var actionsView: some View {
        VStack(spacing: 8) {
            ForEach(payload.actions ?? []) { action in
                Button { guard !submitted else { return }; submitted = true; onSubmit("Je choisis : \(action.label) (action \(action.id)).") } label: {
                    HStack { Text(action.label); Spacer(); Image(systemName: "arrow.right") }
                        .font(Term.mono(12).weight(.semibold)).foregroundColor(Term.text).padding(11)
                        .background(Term.background).clipShape(RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).disabled(submitted)
            }
        }
    }

    @ViewBuilder private var imageView: some View {
        if let raw = payload.imageURL, let url = URL(string: raw), url.scheme == "https" {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
                case .failure: Text("Impossible de charger l’image.").font(Term.mono(11)).foregroundColor(Term.muted)
                default: ProgressView().tint(Term.accent)
                }
            }
        } else {
            Text("Image indisponible.").foregroundColor(Term.muted)
        }
    }

    private var tableView: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                tableRow(payload.columns ?? [], header: true)
                ForEach(Array((payload.rows ?? []).enumerated()), id: \.offset) { _, row in tableRow(row, header: false) }
            }
        }
    }
    private func tableRow(_ row: [String], header: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                Text(cell).font(Term.mono(11).weight(header ? .bold : .regular)).foregroundColor(Term.text)
                    .frame(minWidth: 90, alignment: .leading).padding(8)
            }
        }.background(header ? Term.accent.opacity(0.16) : Term.background)
    }

    private var chartView: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(zip(payload.labels ?? [], payload.values ?? []).enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(item.0).font(Term.mono(11)); Spacer(); Text(item.1.formatted()).font(Term.mono(11).weight(.bold)) }
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 3).fill(Term.accent)
                            .frame(width: geo.size.width * CGFloat(max(0, item.1) / max(1, (payload.values ?? []).map { max(0, $0) }.max() ?? 1)), height: 9)
                    }.frame(height: 9)
                }
            }
        }
    }
}
