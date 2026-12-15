import SwiftUI
import Charts
import UniformTypeIdentifiers

struct ReportsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let tasks = store.data.tasks
        let byStatus = store.statuses.map { s in (s.name, tasks.filter { $0.status == s.id }.count, Color(hex: s.color)) }
        let byPerson = Dictionary(grouping: tasks.flatMap(\.timeLog), by: \.person).map { ($0.key, $0.value.reduce(0) { $0 + $1.hours }) }.sorted { $0.1 > $1.1 }
        let byProject = store.data.projects.map { p in (p.name, tasks.filter { $0.projectId == p.id }.reduce(0) { $0 + $1.totalHours }) }

        Group {
            List {
                Section("Tasks by Status") {
                    Chart(byStatus, id: \.0) { item in
                        BarMark(x: .value("Tasks", item.1), y: .value("Status", item.0))
                            .foregroundStyle(item.2)
                            .annotation(position: .trailing) { Text("\(item.1)").font(.caption) }
                    }
                    .frame(height: CGFloat(max(byStatus.count, 1)) * 44)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Tasks by status chart")
                    .accessibilityValue(byStatus.map { "\($0.0): \($0.1)" }.joined(separator: ", "))
                    ForEach(byStatus, id: \.0) { LabeledContent($0.0, value: "\($0.1)") }
                }
                Section("Tasks by Priority") {
                    ForEach(Priority.allCases) { p in
                        LabeledContent(p.label, value: "\(tasks.filter { $0.priority == p && !$0.isDone }.count) open")
                    }
                }
                Section("Time by Project") {
                    if byProject.allSatisfy({ $0.1 == 0 }) { Text("No time logged yet.").foregroundStyle(.secondary) }
                    ForEach(byProject.filter { $0.1 > 0 }, id: \.0) { LabeledContent($0.0, value: formatHours($0.1)) }
                }
                Section("Time by Person") {
                    if byPerson.isEmpty { Text("No time logged yet.").foregroundStyle(.secondary) }
                    ForEach(byPerson, id: \.0) { LabeledContent($0.0, value: formatHours($0.1)) }
                }
                Section("Recent Activity") {
                    ForEach(store.data.activityLog.suffix(25).reversed()) { a in
                        VStack(alignment: .leading) {
                            Text(a.text)
                            Text(ISO.friendly(a.timestamp)).font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle("Reports")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: CSVFile(text: tasksCSV()), preview: SharePreview("VantagePM tasks.csv")) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private func tasksCSV() -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = ["Name,Status,Priority,Due,Assignee,Project,Progress,Hours"]
        for t in store.data.tasks {
            rows.append([q(t.name), q(store.statusName(t.status)), t.priority.label, t.due, q(t.assignee),
                         q(store.project(t.projectId)?.name ?? ""), "\(t.progress)", "\(t.totalHours)"].joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }
}

struct CSVFile: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName("VantagePM tasks.csv")
    }
}

struct JSONFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("VantagePM data.json")
    }
}

// MARK: - Audit

struct AuditView: View {
    @Environment(AppStore.self) private var store
    @State private var filter = "all"
    @State private var search = ""

    private var criteria: [WCAGCriterion] {
        wcagCriteria.filter { c in
            let s = store.data.auditResults[c.id]?.status
            let statusOK = filter == "all" || (filter == "notset" ? s == nil : s?.rawValue == filter)
            let searchOK = search.isEmpty || c.id.contains(search) || c.name.localizedCaseInsensitiveContains(search)
            return statusOK && searchOK
        }
    }

    var body: some View {
        Group {
            List {
                Section {
                    let counts = AuditStatus.allCases.map { s in (s, store.data.auditResults.values.filter { $0.status == s }.count) }
                    let notSet = wcagCriteria.count - counts.reduce(0) { $0 + $1.1 }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(counts, id: \.0) { s, n in
                                Label("\(s.label): \(n)", systemImage: s.symbol).foregroundStyle(s.color)
                            }
                            Text("Not set: \(notSet)").foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.medium))
                    }
                    .accessibilityElement(children: .combine)
                    Picker("Show", selection: $filter) {
                        Text("All").tag("all")
                        ForEach(AuditStatus.allCases) { Text($0.label).tag($0.rawValue) }
                        Text("Not set").tag("notset")
                    }
                }
                Section("Success Criteria (\(criteria.count))") {
                    ForEach(criteria) { c in
                        NavigationLink {
                            AuditDetail(criterion: c)
                        } label: {
                            AuditRow(criterion: c)
                        }
                    }
                }
            }
            .navigationTitle("WCAG 2.2 Audit")
            .searchable(text: $search, prompt: "Search criteria")
        }
    }
}

struct AuditRow: View {
    @Environment(AppStore.self) private var store
    let criterion: WCAGCriterion

    var body: some View {
        let r = store.data.auditResults[criterion.id]
        HStack {
            Image(systemName: r?.status?.symbol ?? "circle.dashed")
                .foregroundStyle(r?.status?.color ?? .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text("\(criterion.id) \(criterion.name)")
                Text("Level \(criterion.level) · \(r?.status?.label ?? "Not set")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            ForEach(AuditStatus.allCases) { s in
                Button("Mark \(s.label)") { store.setAudit(criterion.id, status: s) }
            }
        }
    }
}

struct AuditDetail: View {
    @Environment(AppStore.self) private var store
    let criterion: WCAGCriterion
    @State private var note = ""

    var body: some View {
        Form {
            Section {
                Text(criterion.desc)
                LabeledContent("Level", value: criterion.level)
            }
            Section("Result") {
                Picker("Result", selection: Binding(
                    get: { store.data.auditResults[criterion.id]?.status },
                    set: { store.setAudit(criterion.id, status: $0) }
                )) {
                    Text("Not set").tag(AuditStatus?.none)
                    ForEach(AuditStatus.allCases) { s in
                        Label { Text(s.label) } icon: { Image(systemName: s.symbol).foregroundStyle(s.color) }
                            .tag(AuditStatus?.some(s))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section("Notes") {
                TextField("Findings, steps to reproduce, affected pages", text: $note, axis: .vertical)
                    .lineLimit(3...10)
                    .onChange(of: note) { _, n in store.setAuditNote(criterion.id, note: n) }
            }
        }
        .navigationTitle(criterion.id)
        .onAppear { note = store.data.auditResults[criterion.id]?.note ?? "" }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(CloudSync.self) private var cloud
    @AppStorage("theme") private var theme = "system"
    @AppStorage("appMode") private var appMode = "a11y"
    @AppStorage("userName") private var userName = ""
    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @AppStorage("agingThresholdDays") private var agingDays = 5
    @State private var importing = false
    @State private var importMessage: String?
    @State private var confirmDeleteAll = false
    @State private var confirmSample = false
    @State private var newStatusName = ""
    @State private var newStatusColor = "#6B2FA3"

    var body: some View {
        Group {
            Form {
                Section("General") {
                    TextField("Your name", text: $userName).textContentType(.name)
                    Picker("Mode", selection: $appMode) {
                        Text("Digital Accessibility").tag("a11y")
                        Text("Project Management").tag("pm")
                    }
                    Toggle("Confirm before deleting", isOn: $confirmOnDelete)
                    Stepper("Flag tasks as aging after \(agingDays) days", value: $agingDays, in: 1...60)
                }
                Section {
                    NavigationLink {
                        AccountView()
                    } label: {
                        LabeledContent {
                            Text(cloud.isSignedIn ? (cloud.session?.email ?? "Signed in") : "Off")
                        } label: {
                            Label("Account and Sync", systemImage: "icloud")
                        }
                    }
                } header: {
                    Text("Cloud Sync")
                } footer: {
                    Text("Sign in with your VantagePM account to keep this device in sync with VantagePM on the web.")
                }
                Section {
                    Picker("Theme", selection: $theme) {
                        Text("Match System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Text size, bold text, increased contrast and reduce motion follow your iOS Accessibility settings.")
                }
                Section("Custom Statuses") {
                    ForEach(store.data.customStatuses) { s in
                        Label { Text(s.name) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color(hex: s.color)) }
                    }
                    .onDelete { idx in idx.map { store.data.customStatuses[$0] }.forEach(store.deleteStatus) }
                    TextField("New status name", text: $newStatusName)
                    Picker("Color", selection: $newStatusColor) {
                        ForEach(projectColors, id: \.1) { Text($0.0).tag($0.1) }
                    }
                    Button("Add Status", systemImage: "plus") {
                        store.addStatus(name: newStatusName.trimmingCharacters(in: .whitespaces), color: newStatusColor)
                        announce("Status \(newStatusName) added.")
                        newStatusName = ""
                    }
                    .disabled(newStatusName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section {
                    ShareLink(item: JSONFile(data: store.exportJSON()), preview: SharePreview("VantagePM data.json")) {
                        Label("Export All Data", systemImage: "square.and.arrow.up")
                    }
                    Button("Import Data", systemImage: "square.and.arrow.down") { importing = true }
                    if let importMessage { Text(importMessage).font(.footnote) }
                } header: {
                    Text("Data")
                } footer: {
                    Text(cloud.isSignedIn
                         ? "Data is stored on this device, encrypted while it is locked, and synced to your VantagePM account. Exports use the same format as VantagePM for Windows and Mac."
                         : "Data is stored only on this device, encrypted while the device is locked. Exports use the same format as VantagePM for Windows and Mac, so you can move data between them.")
                }
                Section {
                    Button("Load Sample Data") { confirmSample = true }
                    Button("Delete All Data", role: .destructive) { confirmDeleteAll = true }
                }
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link("Report an Issue", destination: URL(string: "https://github.com/blindgeek1989/Vantage-PM/issues")!)
                }
            }
            .navigationTitle("Settings")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    try store.importJSON(Data(contentsOf: url))
                    importMessage = "Imported \(store.data.tasks.count) tasks and \(store.data.projects.count) projects."
                } catch {
                    importMessage = "Couldn't import that file. Choose a VantagePM data export."
                }
                announce(importMessage ?? "")
            }
            .confirmationDialog("Delete all data?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Delete All Data", role: .destructive) { store.deleteAllData(); announce("All data deleted.") }
            } message: {
                Text(cloud.isSignedIn
                     ? "Removes every task, project, member and audit result on this device and in your cloud account."
                     : "Removes every task, project, member and audit result on this device.")
            }
            .confirmationDialog("Replace your data with sample data?", isPresented: $confirmSample, titleVisibility: .visible) {
                Button("Load Sample Data", role: .destructive) { store.resetToSampleData(); announce("Sample data loaded.") }
            }
        }
    }
}


// MARK: - Account

struct AccountView: View {
    @Environment(CloudSync.self) private var cloud
    @State private var email = ""
    @State private var password = ""
    @State private var creating = false
    @State private var confirmSignOut = false
    @FocusState private var focus: Field?
    enum Field { case email, password }

    var body: some View {
        @Bindable var cloud = cloud
        Form {
            if !cloud.isConfigured {
                Section {
                    Text("Cloud sync isn't set up for this copy of VantagePM yet.")
                    Text("To turn it on, create a Supabase project, run worker/supabase-setup.sql in its SQL editor, and add the project URL and anon key to ios/VantagePM/CloudSync.swift and docs/supabase.js.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if let s = cloud.session {
                Section("Signed In") {
                    LabeledContent("Account", value: s.email)
                    LabeledContent("Last synced") {
                        if let d = cloud.lastSynced {
                            Text(d, style: .relative) + Text(" ago")
                        } else {
                            Text("Not yet")
                        }
                    }
                    Button {
                        Task { await cloud.syncNow() }
                    } label: {
                        HStack {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                            if cloud.isBusy { Spacer(); ProgressView().accessibilityLabel("Syncing") }
                        }
                    }
                    .disabled(cloud.isBusy)
                }
                Section {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }
                } footer: {
                    Text("Signing out keeps your data on this device. Changes sync automatically a few seconds after you make them, and when you open the app.")
                }
            } else {
                Section {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField(creating ? "Password (at least 8 characters)" : "Password", text: $password)
                        .textContentType(creating ? .newPassword : .password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                } header: {
                    Text(creating ? "Create Account" : "Sign In")
                } footer: {
                    Text("Use the same account you use for VantagePM on the web.")
                }
                Section {
                    Button(action: submit) {
                        HStack {
                            Text(creating ? "Create Account" : "Sign In")
                            if cloud.isBusy { Spacer(); ProgressView().accessibilityLabel("Working") }
                        }
                    }
                    .disabled(cloud.isBusy || email.isEmpty || password.isEmpty)
                    Button(creating ? "I already have an account" : "Create a new account") {
                        creating.toggle()
                        cloud.lastError = nil
                    }
                }
            }
            if let err = cloud.lastError {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Account and Sync")
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await cloud.signOut() } }
        } message: {
            Text("Your data stays on this device but stops syncing.")
        }
        .confirmationDialog(
            "Your account already has data",
            isPresented: Binding(get: { cloud.pendingChoice != nil }, set: { _ in }),
            titleVisibility: .visible
        ) {
            Button("Use Cloud Data") { Task { await cloud.resolveChoice(useCloud: true) } }
            Button("Upload This Device's Data", role: .destructive) { Task { await cloud.resolveChoice(useCloud: false) } }
        } message: {
            Text("This device and your cloud account both have projects and tasks. Using cloud data replaces what is on this device. Uploading replaces what is in your account.")
        }
    }

    private func submit() {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard !e.isEmpty, !password.isEmpty else { announce("Enter your email and password."); return }
        if creating && password.count < 8 { cloud.lastError = "Password must be at least 8 characters."; announce(cloud.lastError!); return }
        Task {
            if creating { await cloud.signUp(email: e, password: password) }
            else { await cloud.signIn(email: e, password: password) }
            if cloud.isSignedIn { password = "" }
        }
    }
}
