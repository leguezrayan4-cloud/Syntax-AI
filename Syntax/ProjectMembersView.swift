import SwiftUI

/// Membres d'un projet : le propriétaire invite (lecteur ou éditeur) et retire ; les autres voient la liste.
struct ProjectMembersView: View {
    let project: ServerProject
    @Environment(\.dismiss) private var dismiss
    @State private var members: [ServerMember] = []
    @State private var username = ""
    @State private var role = "reader"
    @State private var error: String?
    @State private var busy = false

    private var isOwner: Bool { project.role == nil || project.role == "owner" }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("$ membres").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") { dismiss() }.font(Term.mono(16)).foregroundColor(Term.accent)
                }
                Text(project.name).font(Term.mono(14)).foregroundColor(Term.text)
                if !isOwner {
                    Text("Projet partagé\(project.ownerName.map { " par " + $0 } ?? ""). Ton rôle : \(project.role == "reader" ? "lecteur" : "éditeur").")
                        .font(Term.mono(12)).foregroundColor(Term.muted)
                }

                if isOwner {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("inviter quelqu'un").font(Term.mono(11)).foregroundColor(Term.muted)
                        TextField("pseudo", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(Term.mono(14)).foregroundColor(Term.text)
                            .padding(12)
                            .background(Term.panelElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        HStack(spacing: 8) {
                            roleChip("lecteur", "reader")
                            roleChip("éditeur", "editor")
                            Spacer()
                            Button {
                                Task { await invite() }
                            } label: {
                                Text(busy ? "…" : "Inviter")
                                    .font(Term.mono(13)).foregroundColor(Term.onAccent)
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(Term.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                            }
                            .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }

                if let error {
                    Text("! " + error).font(Term.mono(12)).foregroundColor(.red)
                }

                List {
                    ForEach(members) { m in
                        HStack {
                            Text(m.username).font(Term.mono(14)).foregroundColor(Term.text)
                            Spacer()
                            Text(m.role == "reader" ? "lecteur" : "éditeur")
                                .font(Term.mono(11)).foregroundColor(Term.muted)
                        }
                        .listRowBackground(Term.panelElevated)
                        .swipeActions {
                            if isOwner {
                                Button(role: .destructive) { Task { await remove(m) } } label: {
                                    Label("Retirer", systemImage: "person.fill.xmark")
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .padding(16)
        }
        .task { await load() }
    }

    private func roleChip(_ title: String, _ value: String) -> some View {
        Button { role = value } label: {
            Text(title)
                .font(Term.mono(12))
                .foregroundColor(role == value ? Term.onAccent : Term.text)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(role == value ? Term.accent : Term.panelElevated))
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        do { members = try await API.send(MembersReply.self, "GET", "api/projects/\(project.id)/members").members }
        catch { self.error = error.localizedDescription }
    }

    private func invite() async {
        busy = true
        defer { busy = false }
        do {
            let name = username.trimmingCharacters(in: .whitespaces).lowercased()
            members = try await API.send(MembersReply.self, "POST", "api/projects/\(project.id)/members",
                                         body: ["username": name, "role": role]).members
            username = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func remove(_ m: ServerMember) async {
        do { members = try await API.send(MembersReply.self, "DELETE", "api/projects/\(project.id)/members/\(m.userId)").members }
        catch { self.error = error.localizedDescription }
    }
}
