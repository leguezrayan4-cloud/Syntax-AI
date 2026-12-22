import SwiftUI

struct ScheduledTask: Decodable, Identifiable {
    let id: String
    let title: String
    let prompt: String
    let time: String
    let days: [Int]
    let enabled: Bool
}

struct TasksReply: Decodable { let tasks: [ScheduledTask] }
struct TaskUpdateReply: Decodable { let task: ScheduledTask; let tasks: [ScheduledTask] }

enum DayLabel {
    static let short = ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]
    static func text(_ days: [Int]) -> String {
        days.sorted().map { short[$0] }.joined(separator: " ")
    }
}

/// Liste des tâches planifiées : Syntax répond seul à l'heure choisie (fuseau horaire configuré).
struct TasksView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tasks: [ScheduledTask] = []
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("$ tâches planifiées").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button { adding = true } label: {
                        Image(systemName: "plus").foregroundColor(Term.accent)
                    }
                    .accessibilityLabel("Nouvelle tâche")
                    Button("OK") { dismiss() }.font(Term.mono(16)).foregroundColor(Term.accent)
                }
                Text("Syntax répond tout seul à l'heure choisie, même si l'app est fermée. La réponse apparaît dans tes chats, avec ⏰.")
                    .font(Term.mono(12)).foregroundColor(Term.muted)
                if let error {
                    Text("! " + error).font(Term.mono(12)).foregroundColor(.red)
                }
                if tasks.isEmpty {
                    Text("Aucune tâche pour l'instant.")
                        .font(Term.mono(13)).foregroundColor(Term.muted)
                }
                List {
                    ForEach(tasks) { task in
                        row(task)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .padding(16)
        }
        .sheet(isPresented: $adding) {
            NewTaskView { await load() }
        }
        .task { await load() }
    }

    private func row(_ task: ScheduledTask) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title).font(Term.mono(14)).foregroundColor(Term.text)
                Text("\(task.time) · \(DayLabel.text(task.days))")
                    .font(Term.mono(11)).foregroundColor(Term.muted)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { task.enabled },
                set: { value in Task { await setEnabled(task, value) } }
            ))
            .labelsHidden()
            .tint(Term.accent)
        }
        .listRowBackground(Term.panelElevated)
        .swipeActions {
            Button(role: .destructive) { Task { await remove(task) } } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
    }

    private func load() async {
        do { tasks = try await API.send(TasksReply.self, "GET", "api/tasks").tasks }
        catch { self.error = error.localizedDescription }
    }

    private func setEnabled(_ task: ScheduledTask, _ value: Bool) async {
        do {
            let r = try await API.send(TaskUpdateReply.self, "PATCH", "api/tasks/\(task.id)", body: ["enabled": value])
            tasks = r.tasks
        } catch { self.error = error.localizedDescription }
    }

    private func remove(_ task: ScheduledTask) async {
        do { tasks = try await API.send(TasksReply.self, "DELETE", "api/tasks/\(task.id)").tasks }
        catch { self.error = error.localizedDescription }
    }
}

/// Formulaire de création d'une tâche (heure affichée en heure de Paris).
struct NewTaskView: View {
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var prompt = ""
    @State private var time = Date()
    @State private var days: Set<Int> = [1, 2, 3, 4, 5]
    @State private var error: String?
    @State private var saving = false

    private let paris = TimeZone(identifier: "Europe/Paris") ?? .current

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("$ nouvelle tâche").font(Term.mono(17)).foregroundColor(Term.accent)
                        Spacer()
                        Button("Annuler") { dismiss() }.font(Term.mono(14)).foregroundColor(Term.muted)
                    }

                    labeled("titre") {
                        TextField("Point du matin", text: $title)
                            .font(Term.mono(14)).foregroundColor(Term.text)
                            .padding(12)
                            .background(Term.panelElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    labeled("question") {
                        TextEditor(text: $prompt)
                            .font(Term.mono(14)).foregroundColor(Term.text)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 100)
                            .padding(8)
                            .background(Term.panelElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    labeled("heure (Paris)") {
                        DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .environment(\.timeZone, paris)
                    }

                    labeled("jours") {
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { d in
                                Button {
                                    if days.contains(d) { days.remove(d) } else { days.insert(d) }
                                } label: {
                                    Text(DayLabel.short[d])
                                        .font(Term.mono(11))
                                        .foregroundColor(days.contains(d) ? Term.onAccent : Term.text)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(days.contains(d) ? Term.accent : Term.panelElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let error {
                        Text("! " + error).font(Term.mono(12)).foregroundColor(.red)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        Text(saving ? "…" : "Enregistrer")
                            .font(Term.mono(15))
                            .foregroundColor(Term.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Term.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty
                              || prompt.trimmingCharacters(in: .whitespaces).isEmpty || days.isEmpty)
                }
                .padding(16)
            }
        }
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Term.mono(11)).foregroundColor(Term.muted)
            content()
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = paris
        let body: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "prompt": prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            "time": f.string(from: time),
            "days": days.sorted(),
        ]
        do {
            _ = try await API.send(TasksReply.self, "POST", "api/tasks", body: body)
            await onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
