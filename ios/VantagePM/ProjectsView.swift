import SwiftUI

let projectColors: [(String, String)] = [
    ("Blue", "#1547C8"), ("Brown", "#7A4700"), ("Green", "#0A6B3C"),
    ("Purple", "#6B2FA3"), ("Red", "#B3261E"), ("Teal", "#00666B"), ("Gray", "#4A4A4A"),
]

struct ProjectsView: View {
    @Environment(AppStore.self) private var store
    @State private var selection: Int?
    @State private var editing: Project?
    @State private var pendingDelete: Project?
    @State private var pendingDeleteName: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if store.data.projects.isEmpty {
                    ContentUnavailableView("No Projects", systemImage: "folder", description: Text("Tap Add to create a project."))
                }
                ForEach(store.data.projects) { p in
                    ProjectHealthRow(project: p)
                        .tag(p.id)
                        .swipeActions {
                            Button(role: .destructive) {
                                pendingDelete = p; pendingDeleteName = p.name
                            } label: { Label("Delete", systemImage: "trash") }
                            Button { editing = p } label: { Label("Edit", systemImage: "pencil") }
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = p }
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = p; pendingDeleteName = p.name }
                        }
                        .accessibilityAction(named: "Edit") { editing = p }
                }
            }
            .navigationTitle("Projects")
            .navigationSplitViewColumnWidth(min: 320, ideal: 420, max: 520)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = store.newProject() } label: { Label("Add Project", systemImage: "plus") }
                }
                ToolbarItem(placement: .secondaryAction) { UndoButton() }
            }
            .sheet(item: $editing) { p in
                ProjectEditor(project: p)
            }
            .confirmDelete($pendingDeleteName) {
                if let p = pendingDelete {
                    if selection == p.id { selection = nil }
                    store.deleteProject(p)
                }
            }
        } detail: {
            if let id = selection, let p = store.data.projects.first(where: { $0.id == id }) {
                NavigationStack { ProjectDetail(project: p) }
            } else {
                ContentUnavailableView("Select a Project", systemImage: "folder")
            }
        }
    }
}

struct ProjectEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var project: Project
    @State private var showError = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Project name (required)", text: $project.name)
                if showError { Text("Enter a project name.").font(.caption).foregroundStyle(.red) }
                TextField("Description", text: $project.desc, axis: .vertical).lineLimit(2...5)
                Picker("Color", selection: $project.color) {
                    ForEach(projectColors, id: \.1) { name, hex in
                        Label { Text(name) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color(hex: hex)) }
                            .tag(hex)
                    }
                }
            }
            .navigationTitle(store.data.projects.contains { $0.id == project.id } ? "Edit Project" : "New Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        project.name = project.name.trimmingCharacters(in: .whitespaces)
                        guard !project.name.isEmpty else { showError = true; announce("Enter a project name."); return }
                        store.upsert(project)
                        announce("Project saved.")
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ProjectDetail: View {
    @Environment(AppStore.self) private var store
    @AppStorage("userName") private var userName = ""
    let project: Project
    @State private var editingMilestone: Milestone?
    @State private var noteText = ""
    @State private var showingNewTask = false

    var body: some View {
        let tasks = store.data.tasks.filter { $0.projectId == project.id }.sorted { $0.due < $1.due }
        let milestones = store.data.milestones.filter { $0.projectId == project.id }.sorted { $0.date < $1.date }
        List {
            Section {
                if !project.desc.isEmpty { Text(project.desc) }
                ProjectHealthRow(project: project)
                let hours = tasks.reduce(0) { $0 + $1.totalHours }
                LabeledContent("Time logged", value: formatHours(hours))
            }
            Section("Tasks (\(tasks.count))") {
                ForEach(tasks) { t in
                    NavigationLink { TaskEditorView(task: t, isNew: false) } label: { TaskRow(task: t) }
                }
                Button("Add Task to Project", systemImage: "plus") { showingNewTask = true }
            }
            Section("Milestones") {
                ForEach(milestones) { m in
                    Button { editingMilestone = m } label: {
                        VStack(alignment: .leading) {
                            Text(m.name).foregroundStyle(.primary)
                            Text(DateUtil.friendly(m.date)).font(.caption).foregroundStyle(.secondary)
                            if !m.desc.isEmpty { Text(m.desc).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .accessibilityHint("Edit milestone")
                }
                .onDelete { idx in idx.map { milestones[$0] }.forEach(store.deleteMilestone) }
                Button("Add Milestone", systemImage: "flag") { editingMilestone = store.newMilestone(projectId: project.id) }
            }
            Section("Team Notes") {
                ForEach(store.notes(for: project).reversed()) { n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.text)
                        Text("\(n.author) · \(ISO.friendly(n.timestamp))").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                TextField("Write a note", text: $noteText, axis: .vertical)
                Button("Add Note", systemImage: "note.text.badge.plus") {
                    store.addNote(noteText.trimmingCharacters(in: .whitespacesAndNewlines), author: userName.isEmpty ? "Me" : userName, to: project)
                    noteText = ""
                }
                .disabled(noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(project.name)
        .sheet(item: $editingMilestone) { m in MilestoneEditor(milestone: m) }
        .sheet(isPresented: $showingNewTask) {
            NavigationStack {
                TaskEditorView(task: { var t = store.newTask(); t.projectId = project.id; return t }(), isNew: true)
            }
        }
    }
}

struct MilestoneEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var milestone: Milestone

    var body: some View {
        NavigationStack {
            Form {
                TextField("Milestone name (required)", text: $milestone.name)
                DatePicker("Date", selection: Binding(get: { milestone.dateValue }, set: { milestone.date = DateUtil.string(from: $0) }), displayedComponents: .date)
                Picker("Project", selection: $milestone.projectId) {
                    Text("None").tag(Int?.none)
                    ForEach(store.data.projects) { Text($0.name).tag(Int?.some($0.id)) }
                }
                TextField("Description", text: $milestone.desc, axis: .vertical)
            }
            .navigationTitle("Milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !milestone.name.trimmingCharacters(in: .whitespaces).isEmpty else { announce("Enter a milestone name."); return }
                        store.upsert(milestone); announce("Milestone saved."); dismiss()
                    }
                }
            }
        }
    }
}

struct TeamView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: Member?
    @State private var pendingDelete: Member?
    @State private var pendingDeleteName: String?

    var body: some View {
        Group {
            List {
                if store.data.members.isEmpty {
                    ContentUnavailableView("No Team Members", systemImage: "person.3", description: Text("Tap Add to add someone."))
                }
                let maxOpen = store.data.members.map { store.openCount(for: $0) }.max() ?? 0
                ForEach(store.data.members) { m in
                    let count = store.openCount(for: m)
                    HStack(spacing: 12) {
                        Text(m.initials)
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(.tint.opacity(0.2), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text(m.name).font(.body.weight(.medium))
                            Text([m.role, m.dept].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("\(count) open")
                            if count == maxOpen && count >= 4 {
                                Text("Heavy load").font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAction(named: "Edit") { editing = m }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = m }
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = m; pendingDeleteName = m.name } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("Team")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = store.newMember() } label: { Label("Add Member", systemImage: "person.badge.plus") }
                }
                ToolbarItem(placement: .secondaryAction) { UndoButton() }
            }
            .sheet(item: $editing) { m in MemberEditor(member: m) }
            .confirmDelete($pendingDeleteName) { if let m = pendingDelete { store.deleteMember(m) } }
        }
    }
}

struct MemberEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var member: Member

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (required)", text: $member.name).textContentType(.name)
                TextField("Email", text: $member.email)
                    .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("Role", text: $member.role)
                TextField("Department", text: $member.dept)
            }
            .navigationTitle("Team Member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !member.name.trimmingCharacters(in: .whitespaces).isEmpty else { announce("Enter a name."); return }
                        store.upsert(member); announce("Member saved."); dismiss()
                    }
                }
            }
        }
    }
}
