import SwiftUI

enum TaskSort: String, CaseIterable, Identifiable {
    case due, priority, name, status
    var id: String { rawValue }
    var label: String {
        switch self { case .due: "Due date"; case .priority: "Priority"; case .name: "Name"; case .status: "Status" }
    }
}

/// Task list with a detail pane. On iPad and on an unfolded iPhone Duo the list
/// and the selected task show side by side; on a phone they stack.
struct TasksView: View {
    @Environment(AppStore.self) private var store
    @State private var selection: Int?
    @State private var search = ""
    @State private var filterStatus = "all"
    @State private var filterPriority = "all"
    @State private var filterProject = -1
    @State private var sort: TaskSort = .due
    @State private var showingNew = false
    @State private var pendingDelete: PMTask?
    @State private var pendingDeleteName: String?

    var filtered: [PMTask] {
        var ts = store.data.tasks
        if filterStatus != "all" { ts = ts.filter { $0.status == filterStatus } }
        if filterPriority != "all" { ts = ts.filter { $0.priority.rawValue == filterPriority } }
        if filterProject != -1 { ts = ts.filter { ($0.projectId ?? 0) == filterProject } }
        if !search.isEmpty {
            ts = ts.filter {
                $0.name.localizedCaseInsensitiveContains(search) ||
                $0.desc.localizedCaseInsensitiveContains(search) ||
                $0.assignee.localizedCaseInsensitiveContains(search)
            }
        }
        ts.sort { a, b in
            if a.pinned != b.pinned { return a.pinned }
            switch sort {
            case .due: return a.due < b.due
            case .priority: return a.priority.sortRank < b.priority.sortRank
            case .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .status: return store.statusName(a.status) < store.statusName(b.status)
            }
        }
        return ts
    }

    var filtersActive: Bool { filterStatus != "all" || filterPriority != "all" || filterProject != -1 }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        search.isEmpty ? "No Tasks" : "No Results",
                        systemImage: "checklist",
                        description: Text(search.isEmpty ? "Tap Add to create a task." : "No tasks match \"\(search)\".")
                    )
                }
                ForEach(filtered) { task in
                    TaskRow(task: task)
                        .tag(task.id)
                        .swipeActions(edge: .leading) {
                            Button {
                                store.toggleDone(task)
                            } label: {
                                Label(task.isDone ? "Not Done" : "Done", systemImage: "checkmark")
                            }
                            .tint(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                pendingDelete = task
                                pendingDeleteName = task.name
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                store.togglePin(task)
                            } label: {
                                Label(task.pinned ? "Unpin" : "Pin", systemImage: "pin")
                            }
                            .tint(.orange)
                        }
                        .contextMenu {
                            Button(task.isDone ? "Mark Not Done" : "Mark Done", systemImage: "checkmark") { store.toggleDone(task) }
                            Button(task.pinned ? "Unpin" : "Pin", systemImage: "pin") { store.togglePin(task) }
                            Menu("Set Status", systemImage: "arrow.triangle.2.circlepath") {
                                ForEach(store.statuses) { s in
                                    Button(s.name) { store.setStatus(task, s.id) }
                                }
                            }
                            Divider()
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDelete = task
                                pendingDeleteName = task.name
                            }
                        }
                }
            }
            .navigationTitle("Tasks")
            .navigationSplitViewColumnWidth(min: 320, ideal: 420, max: 520)
            .searchable(text: $search, prompt: "Search tasks")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingNew = true } label: { Label("Add Task", systemImage: "plus") }
                        .keyboardShortcut("n", modifiers: .command)
                }
                ToolbarItem(placement: .secondaryAction) { filterMenu }
                ToolbarItem(placement: .secondaryAction) { UndoButton() }
            }
            .sheet(isPresented: $showingNew) {
                NavigationStack {
                    TaskEditorView(task: store.newTask(), isNew: true)
                }
            }
            .confirmDelete($pendingDeleteName) {
                if let t = pendingDelete {
                    if selection == t.id { selection = nil }
                    store.deleteTask(t)
                }
            }
        } detail: {
            if let id = selection, let task = store.task(id) {
                NavigationStack {
                    TaskEditorView(task: task, isNew: false)
                        .id(id)
                }
            } else {
                ContentUnavailableView("Select a Task", systemImage: "checklist", description: Text("Choose a task to see its details."))
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(TaskSort.allCases) { Text($0.label).tag($0) }
            }
            Picker("Status", selection: $filterStatus) {
                Text("All statuses").tag("all")
                ForEach(store.statuses) { Text($0.name).tag($0.id) }
            }
            Picker("Priority", selection: $filterPriority) {
                Text("All priorities").tag("all")
                ForEach(Priority.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Picker("Project", selection: $filterProject) {
                Text("All projects").tag(-1)
                Text("No project").tag(0)
                ForEach(store.data.projects) { Text($0.name).tag($0.id) }
            }
            if filtersActive {
                Button("Clear Filters", systemImage: "xmark") {
                    filterStatus = "all"; filterPriority = "all"; filterProject = -1
                    announce("Filters cleared.")
                }
            }
        } label: {
            Label(filtersActive ? "Sort and Filter, filters on" : "Sort and Filter",
                  systemImage: filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }
}

/// Create or edit a task. Changes are kept in a draft until you tap Save,
/// matching the desktop app's Save/Cancel behavior.
struct TaskEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("userName") private var userName = ""
    @State private var draft: PMTask
    @State private var showNameError = false
    @State private var newComment = ""
    @State private var logHours = 0.25
    @State private var logNote = ""
    @State private var attachName = ""
    @State private var attachURL = ""
    @State private var attachError: String?
    @FocusState private var nameFocused: Bool
    let isNew: Bool

    init(task: PMTask, isNew: Bool) {
        _draft = State(initialValue: task)
        self.isNew = isNew
    }

    private var hasChanges: Bool { store.task(draft.id) != draft }

    var body: some View {
        Form {
            Section("Details") {
                VStack(alignment: .leading) {
                    TextField("Task name (required)", text: $draft.name)
                        .focused($nameFocused)
                        .accessibilityLabel("Task name, required")
                    if showNameError {
                        Text("Enter a task name.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                TextField("Description", text: $draft.desc, axis: .vertical)
                    .lineLimit(2...6)
                DatePicker("Due date", selection: Binding(
                    get: { draft.dueDate },
                    set: { draft.due = DateUtil.string(from: $0) }
                ), displayedComponents: .date)
                Picker("Priority", selection: $draft.priority) {
                    ForEach(Priority.allCases) { Text($0.label).tag($0) }
                }
                if suggestedHigh {
                    Button("Suggestion: due soon, make it High priority") { draft.priority = .high }
                        .font(.footnote)
                }
                Picker("Status", selection: $draft.status) {
                    ForEach(store.statuses) { Text($0.name).tag($0.id) }
                }
                Picker("Project", selection: $draft.projectId) {
                    Text("None").tag(Int?.none)
                    ForEach(store.data.projects) { Text($0.name).tag(Int?.some($0.id)) }
                }
                Picker("Assignee", selection: $draft.assignee) {
                    Text("Unassigned").tag("")
                    ForEach(store.data.members) { m in
                        Text("\(m.name) (\(store.openCount(for: m)) open)").tag(m.name)
                    }
                    if !draft.assignee.isEmpty && !store.data.members.contains(where: { $0.name == draft.assignee }) {
                        Text(draft.assignee).tag(draft.assignee)
                    }
                }
                Picker("Repeats", selection: $draft.recur) {
                    ForEach(Recurrence.allCases) { Text($0.label).tag($0) }
                }
                VStack(alignment: .leading) {
                    Text("Progress: \(draft.progress)%")
                    Slider(value: Binding(get: { Double(draft.progress) }, set: { draft.progress = Int($0) }), in: 0...100, step: 5) {
                        Text("Progress")
                    }
                    .accessibilityValue("\(draft.progress) percent")
                }
                Toggle("Pinned", isOn: $draft.pinned)
            }

            if !isNew { timerSection }

            Section("Time Log") {
                ForEach(draft.timeLog) { e in
                    VStack(alignment: .leading) {
                        Text("\(formatHours(e.hours)) by \(e.person)")
                        Text([e.note, ISO.friendly(e.date)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { draft.timeLog.remove(atOffsets: $0) }
                Stepper("Hours: \(formatHours(logHours))", value: $logHours, in: 0.25...24, step: 0.25)
                TextField("Note (optional)", text: $logNote)
                Button("Log Time", systemImage: "plus.circle") {
                    draft.timeLog.append(TimeEntry(person: userName.isEmpty ? "Me" : userName, hours: logHours, note: logNote, date: ISO.now()))
                    logNote = ""
                    announce("Logged \(formatHours(logHours)). Total \(formatHours(draft.totalHours)).")
                }
                if !draft.timeLog.isEmpty {
                    Text("Total: \(formatHours(draft.totalHours))").font(.footnote.weight(.semibold))
                }
            }

            Section("Comments") {
                ForEach(draft.comments) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.text)
                        Text("\(c.author) · \(ISO.friendly(c.timestamp))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { draft.comments.remove(atOffsets: $0) }
                TextField("Add a comment", text: $newComment, axis: .vertical)
                Button("Add Comment", systemImage: "text.bubble") {
                    let text = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    draft.comments.append(Comment(author: userName.isEmpty ? "Me" : userName, text: text, timestamp: ISO.now()))
                    newComment = ""
                    announce("Comment added.")
                }
                .disabled(newComment.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section("Links") {
                ForEach(draft.attachments) { a in
                    if let url = URL(string: a.url) {
                        Link(a.name.isEmpty ? a.url : a.name, destination: url)
                    } else {
                        Text(a.name)
                    }
                }
                .onDelete { draft.attachments.remove(atOffsets: $0) }
                TextField("Link name", text: $attachName)
                TextField("https://", text: $attachURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Link address")
                if let attachError {
                    Text(attachError).font(.caption).foregroundStyle(.red)
                }
                Button("Add Link", systemImage: "link") { addAttachment() }
                    .disabled(attachURL.isEmpty)
            }

            Section("Depends On") {
                ForEach(draft.dependencies, id: \.self) { id in
                    if let t = store.task(id) {
                        Label(t.name, systemImage: t.isDone ? "checkmark.circle.fill" : "circle")
                            .accessibilityLabel("\(t.name), \(t.isDone ? "done" : "not done")")
                    }
                }
                .onDelete { draft.dependencies.remove(atOffsets: $0) }
                let candidates = store.data.tasks.filter { $0.id != draft.id && !draft.dependencies.contains($0.id) }
                if !candidates.isEmpty {
                    Menu("Add Dependency", systemImage: "plus") {
                        ForEach(candidates) { t in
                            Button(t.name) { draft.dependencies.append(t.id) }
                        }
                    }
                }
            }
        }
        .navigationTitle(isNew ? "New Task" : (draft.name.isEmpty ? "Task" : draft.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            } else if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Revert") {
                        if let t = store.task(draft.id) { draft = t }
                        announce("Changes discarded.")
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!isNew && !hasChanges)
            }
        }
        .onAppear { if isNew { nameFocused = true } }
        .onChange(of: store.task(draft.id)?.timeLog) { _, newLog in
            // Keep timer entries that were logged while this editor was open.
            if let newLog, newLog.count > draft.timeLog.count { draft.timeLog = newLog }
        }
    }

    private var suggestedHigh: Bool {
        draft.priority != .high && !draft.isDone &&
        draft.dueDate <= (Calendar.current.date(byAdding: .day, value: 2, to: DateUtil.startOfToday) ?? Date())
    }

    @ViewBuilder private var timerSection: some View {
        Section("Timer") {
            if store.timerTaskId == draft.id, let start = store.timerStart {
                TimelineView(.periodic(from: start, by: 1)) { ctx in
                    let s = Int(ctx.date.timeIntervalSince(start))
                    Text(String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60))
                        .font(.title2.monospacedDigit())
                        .accessibilityLabel("Elapsed \(s / 60) minutes")
                }
                Button("Stop and Log Time", systemImage: "stop.circle") {
                    store.stopTimer(person: userName)
                }
            } else {
                Button("Start Timer", systemImage: "play.circle") {
                    store.startTimer(draft)
                }
                Text("Time is rounded up to the next 15 minutes when you stop.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func addAttachment() {
        let s = attachURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else {
            attachError = "Enter a web address starting with https://"
            announce(attachError ?? "")
            return
        }
        draft.attachments.append(Attachment(name: attachName.isEmpty ? s : attachName, url: s))
        attachName = ""; attachURL = ""; attachError = nil
        announce("Link added.")
    }

    private func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.name.isEmpty else {
            showNameError = true
            nameFocused = true
            announce("Enter a task name.")
            return
        }
        showNameError = false
        let wasDone = store.task(draft.id)?.isDone ?? false
        if draft.isDone && !wasDone, !isNew {
            // Let the store handle completion so recurring tasks repeat.
            var pre = draft; pre.status = store.task(draft.id)?.status ?? "todo"
            store.upsert(pre)
            store.setStatus(pre, "done")
        } else {
            store.upsert(draft)
        }
        announce(isNew ? "Task \(draft.name) added." : "Task saved.")
        if isNew { dismiss() }
    }
}
