import SwiftUI

struct RemindersView: View {
    var embedded: Bool = false
    /// Ouvre directement ce rappel (utilisé par la recherche unifiée).
    var focusID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ReminderStore.shared
    @State private var showNew = false
    @State private var editing: Reminder?
    @State private var pendingDelete: Reminder?
    @State private var permissionDenied = false

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 12) {
                header
                if let message = store.lastError {
                    Text(message).font(.system(size: 12)).foregroundColor(Term.muted)
                }
                if store.reminders.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .padding(16)
        }
        .task {
            await store.load()
            if let focusID, let reminder = store.reminders.first(where: { $0.id == focusID }) { editing = reminder }
            let granted = await store.requestNotificationPermission()
            permissionDenied = !granted
        }
        .sheet(isPresented: $showNew) { ReminderEditorSheet(reminder: nil, store: store) }
        .sheet(item: $editing) { r in ReminderEditorSheet(reminder: r, store: store) }
        .alert("Supprimer ce rappel ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                if let p = pendingDelete { store.delete(p.id) }
                pendingDelete = nil
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Rappels", systemImage: "bell")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(Term.accent)
            Spacer()
            Button {
                Haptics.play(.navigation)
                showNew = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Term.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Term.accent))
            }
            .accessibilityLabel("Nouveau rappel")
            if !embedded {
                Button("OK") {
                    Haptics.play(.navigation)
                    dismiss()
                }
                .font(Term.mono(14))
                .foregroundColor(Term.accent)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Term.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "bell.slash").font(.system(size: 34)).foregroundColor(Term.muted)
            Text("Aucun rappel pour l'instant.").font(Term.mono(13)).foregroundColor(Term.muted)
            if permissionDenied {
                Text("Active les notifications dans Réglages pour être alerté.")
                    .font(Term.mono(11)).foregroundColor(Term.muted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(store.reminders) { reminder in
                    HStack(spacing: 10) {
                        Button {
                            Haptics.play(.navigation)
                            store.update(reminder.id, done: !reminder.done)
                        } label: {
                            Image(systemName: reminder.done ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(reminder.done ? Term.accent : Term.muted)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                                .font(Term.mono(15))
                                .foregroundColor(reminder.done ? Term.muted : Term.text)
                                .strikethrough(reminder.done)
                            Text(subtitle(for: reminder))
                                .font(Term.mono(11))
                                .foregroundColor(Term.muted)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(Term.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Term.border, lineWidth: 1))
                    .onTapGesture {
                        Haptics.play(.navigation)
                        editing = reminder
                    }
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = reminder } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button { editing = reminder } label: { Label("Modifier", systemImage: "pencil") }
                        Button(role: .destructive) { pendingDelete = reminder } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private func subtitle(for reminder: Reminder) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let base = formatter.string(from: reminder.date)
        switch reminder.repeats {
        case .none: return base
        case .daily: return "Tous les jours à " + reminder.date.formatted(date: .omitted, time: .shortened)
        case .weekly: return "Chaque semaine, " + base
        }
    }
}

private struct ReminderEditorSheet: View {
    let reminder: Reminder?
    @ObservedObject var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var date: Date
    @State private var repeats: Reminder.Repeat

    init(reminder: Reminder?, store: ReminderStore) {
        self.reminder = reminder
        self.store = store
        _title = State(initialValue: reminder?.title ?? "")
        _date = State(initialValue: reminder?.date ?? Date().addingTimeInterval(3600))
        _repeats = State(initialValue: reminder?.repeats ?? .none)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Titre") { TextField("ex. Appeler le dentiste", text: $title) }
                Section("Quand") {
                    DatePicker("Date et heure", selection: $date)
                    Picker("Répétition", selection: $repeats) {
                        Text("Une seule fois").tag(Reminder.Repeat.none)
                        Text("Tous les jours").tag(Reminder.Repeat.daily)
                        Text("Toutes les semaines").tag(Reminder.Repeat.weekly)
                    }
                }
            }
            .navigationTitle(reminder == nil ? "Nouveau rappel" : "Modifier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        if let reminder {
                            store.update(reminder.id, title: t, date: date, repeats: repeats)
                        } else {
                            store.create(title: t, date: date, repeats: repeats)
                        }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
