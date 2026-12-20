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
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundColor(Term.accent)
                    Text("Ce composant interactif est invalide ou incomplet.").font(.system(size: 13)).foregroundColor(Term.muted)
                }
                .padding(14).background(Term.panel, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .onAppear(perform: decode)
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
                        .background(Term.background, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Term.border, lineWidth: 1))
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
                .background(accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            .background(selected ? accent.opacity(0.10) : Term.background, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? accent.opacity(0.55) : Term.border.opacity(0.7), lineWidth: 1))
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
        }.padding(12).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private func actions(_ value: SyntaxComponent) -> some View {
        VStack(spacing: 8) {
            ForEach(value.actions ?? []) { action in
                Button { selectedAction = action.id; UIPasteboard.general.string = action.label; NotificationCenter.default.post(name: .syntaxInteractiveSubmit, object: "Mon choix : \(action.label)"); showCopied = true; Haptics.play(.success) } label: {
                    HStack { Text(action.label).font(.system(size: 14, weight: .semibold)); Spacer(); Image(systemName: selectedAction == action.id ? "checkmark.circle.fill" : "arrow.up.right.circle") }
                        .foregroundColor(selectedAction == action.id ? accent : Term.text).padding(13)
                        .background(selectedAction == action.id ? accent.opacity(0.10) : Term.background, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Term.border, lineWidth: 1))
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
            }.clipShape(RoundedRectangle(cornerRadius: 12))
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
        if let raw = value.imageURL, let url = URL(string: raw), url.scheme == "https" {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
                case .failure: Label("Image indisponible", systemImage: "photo").foregroundColor(Term.muted)
                default: ProgressView().tint(accent).frame(maxWidth: .infinity).padding()
                }
            }
        } else { unsupported }
    }

    private var unsupported: some View { Text("Ce type de composant n'est pas pris en charge.").font(.system(size: 12)).foregroundColor(Term.muted) }
    private func icon(for kind: String) -> String { ["questionnaire":"list.clipboard", "quiz":"checkmark.seal", "actions":"hand.tap", "table":"tablecells", "chart":"chart.bar", "image":"photo" ][kind] ?? "square.grid.2x2" }
    private func label(for kind: String) -> String { ["questionnaire":"Questionnaire", "quiz":"Quiz interactif", "actions":"Choix", "table":"Tableau", "chart":"Graphique", "image":"Image" ][kind] ?? "Composant" }
    private func decode() {
        let cleaned = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = cleaned.data(using: .utf8) else { return }
        let payload: Data
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let nested = object["component"],
           let nestedData = try? JSONSerialization.data(withJSONObject: nested) {
            payload = nestedData
        } else {
            payload = data
        }
        guard let decoded = try? JSONDecoder().decode(SyntaxComponent.self, from: payload) else { return }
        component = decoded
    }
}


extension Notification.Name {
    static let syntaxInteractiveSubmit = Notification.Name("SyntaxInteractiveSubmit")
}
