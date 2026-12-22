import SwiftUI

struct ToDoView: View {
    var embedded: Bool = false
    /// Ouvre directement cette tâche (utilisé par la recherche unifiée).
    var focusID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ToDoStore.shared
    @State private var showNew = false
    @State private var editing: ToDoItem?
    @State private var pendingDelete: ToDoItem?

    private var pending: [ToDoItem] { store.items.filter { !$0.done } }
    private var completed: [ToDoItem] { store.items.filter(\.done) }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 12) {
                header
                if store.items.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showNew) { ToDoEditorSheet(item: nil, store: store) }
        .onAppear {
            if let focusID, let item = store.items.first(where: { $0.id == focusID }) { editing = item }
        }
        .sheet(item: $editing) { item in ToDoEditorSheet(item: item, store: store) }
        .alert("Supprimer cette tâche ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                if let p = pendingDelete { store.delete(p.id) }
                pendingDelete = nil
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Tâches", systemImage: "checklist")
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
            .accessibilityLabel("Nouvelle tâche")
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
            Image(systemName: "checklist").font(.system(size: 34)).foregroundColor(Term.muted)
            Text("Aucune tâche pour l'instant.").font(Term.mono(13)).foregroundColor(Term.muted)
            Spacer()
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if !pending.isEmpty {
                    section(title: "À faire", items: pending)
                }
                if !completed.isEmpty {
                    section(title: "Terminées", items: completed)
                }
            }
        }
    }

    private func section(title: String, items: [ToDoItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Term.mono(12)).foregroundColor(Term.muted)
            ForEach(items) { item in
                row(item)
            }
        }
    }

    private func row(_ item: ToDoItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    Haptics.play(.navigation)
                    store.update(item.id, done: !item.done)
                } label: {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(item.done ? Term.accent : priorityColor(item.priority))
                }
                Text(item.title)
                    .font(Term.mono(15))
                    .foregroundColor(item.done ? Term.muted : Term.text)
                    .strikethrough(item.done)
                Spacer()
                if let due = item.dueDate {
                    Text(due.formatted(date: .abbreviated, time: .omitted))
                        .font(Term.mono(11))
                        .foregroundColor(Term.muted)
                }
            }
            if !item.subitems.isEmpty {
                ForEach(item.subitems) { sub in
                    HStack(spacing: 8) {
                        Image(systemName: sub.done ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12))
                            .foregroundColor(Term.muted)
                        Text(sub.title)
                            .font(Term.mono(12))
                            .foregroundColor(Term.muted)
                            .strikethrough(sub.done)
                    }
                    .padding(.leading, 26)
                }
            }
        }
        .padding(12)
        .background(Term.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Term.border, lineWidth: 1))
        .onTapGesture {
            Haptics.play(.navigation)
            editing = item
        }
        .swipeActions {
            Button(role: .destructive) { pendingDelete = item } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
        .contextMenu {
            Button { editing = item } label: { Label("Modifier", systemImage: "pencil") }
            Button(role: .destructive) { pendingDelete = item } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
    }

    private func priorityColor(_ p: ToDoItem.Priority) -> Color {
        switch p {
        case .low: return Term.muted
        case .normal: return Term.border
        case .high: return Term.accent
        }
    }
}

private struct ToDoEditorSheet: View {
    let item: ToDoItem?
    @ObservedObject var store: ToDoStore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var priority: ToDoItem.Priority
    @State private var hasDueDate: Bool
    @State private var dueDate: Date
    @State private var newSubitem = ""
    @State private var subitems: [ToDoSubItem]

    init(item: ToDoItem?, store: ToDoStore) {
        self.item = item
        self.store = store
        _title = State(initialValue: item?.title ?? "")
        _priority = State(initialValue: item?.priority ?? .normal)
        _hasDueDate = State(initialValue: item?.dueDate != nil)
        _dueDate = State(initialValue: item?.dueDate ?? Date())
        _subitems = State(initialValue: item?.subitems ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Titre") { TextField("ex. Finir le rapport", text: $title) }
                Section("Priorité") {
                    Picker("Priorité", selection: $priority) {
                        Text("Basse").tag(ToDoItem.Priority.low)
                        Text("Normale").tag(ToDoItem.Priority.normal)
                        Text("Haute").tag(ToDoItem.Priority.high)
                    }
                }
                Section("Échéance") {
                    Toggle("Avec échéance", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("Date", selection: $dueDate, displayedComponents: .date)
                    }
                }
                Section("Sous-tâches") {
                    ForEach($subitems) { $sub in
                        HStack {
                            Button { sub.done.toggle() } label: {
                                Image(systemName: sub.done ? "checkmark.square.fill" : "square")
                            }
                            TextField("sous-tâche", text: $sub.title)
                        }
                    }
                    .onDelete { subitems.remove(atOffsets: $0) }
                    HStack {
                        TextField("ajouter une sous-tâche…", text: $newSubitem)
                        Button("Ajouter") {
                            let t = newSubitem.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !t.isEmpty else { return }
                            subitems.append(ToDoSubItem(title: t))
                            newSubitem = ""
                        }
                        .disabled(newSubitem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(item == nil ? "Nouvelle tâche" : "Modifier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        let due: Date? = hasDueDate ? dueDate : nil
                        if let item {
                            store.update(item.id, title: t, priority: priority, dueDate: .some(due), subitems: subitems)
                        } else {
                            let created = store.create(title: t, priority: priority, dueDate: due)
                            store.update(created.id, subitems: subitems)
                        }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
