import SwiftUI

struct DashboardView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("userName") private var userName = ""
    @Binding var section: AppSection
    @State private var showingNew = false
    @State private var showingBriefing = false

    private var open: [PMTask] { store.data.tasks.filter { !$0.isDone } }
    private var overdue: [PMTask] { open.filter(\.isOverdue).sorted { $0.due < $1.due } }
    private var dueToday: [PMTask] { open.filter(\.isDueToday) }
    private var pinned: [PMTask] { open.filter(\.pinned) }
    private var upcomingMilestones: [Milestone] {
        store.data.milestones.filter { $0.dateValue >= DateUtil.startOfToday }.sorted { $0.date < $1.date }.prefix(5).map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(greeting)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StatCard(title: "Open Tasks", value: "\(open.count)", symbol: "tray.full", tint: .blue)
                        StatCard(title: "Due Today", value: "\(dueToday.count)", symbol: "clock", tint: .orange)
                        StatCard(title: "Overdue", value: "\(overdue.count)", symbol: "exclamationmark.triangle", tint: .red)
                        StatCard(title: "Completed", value: "\(store.data.tasks.filter(\.isDone).count)", symbol: "checkmark.seal", tint: .green)
                    }

                    if store.timerTaskId != nil, let t = store.task(store.timerTaskId!) {
                        HStack {
                            Label("Timer running: \(t.name)", systemImage: "timer")
                            Spacer()
                            Button("Stop") { store.stopTimer(person: userName) }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding()
                        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    }

                    taskSection("Overdue", overdue, empty: "Nothing overdue. Nice work.")
                    taskSection("Due Today", dueToday, empty: "Nothing due today.")
                    if !pinned.isEmpty { taskSection("Pinned", pinned, empty: "") }

                    VStack(alignment: .leading, spacing: 8) {
                        header("Project Health")
                        if store.data.projects.isEmpty {
                            Text("No projects yet.").foregroundStyle(.secondary)
                        }
                        ForEach(store.data.projects) { p in
                            ProjectHealthRow(project: p)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        header("Upcoming Milestones")
                        if upcomingMilestones.isEmpty {
                            Text("No upcoming milestones.").foregroundStyle(.secondary)
                        }
                        ForEach(upcomingMilestones) { m in
                            HStack {
                                Image(systemName: "flag.checkered").accessibilityHidden(true)
                                VStack(alignment: .leading) {
                                    Text(m.name).font(.body.weight(.medium))
                                    Text([DateUtil.friendly(m.date), store.project(m.projectId)?.name].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Dashboard")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingNew = true } label: { Label("Add Task", systemImage: "plus") }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button { showingBriefing = true } label: { Label("Daily Briefing", systemImage: "sun.max") }
                }
            }
            .sheet(isPresented: $showingNew) {
                NavigationStack { TaskEditorView(task: store.newTask(), isNew: true) }
            }
            .sheet(isPresented: $showingBriefing) {
                BriefingView(text: briefing)
            }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
        return userName.isEmpty ? part : "\(part), \(userName)"
    }

    private var briefing: String {
        var s = "\(greeting). You have \(open.count) open tasks. "
        s += overdue.isEmpty ? "Nothing is overdue. " : "\(overdue.count) overdue: \(overdue.prefix(3).map(\.name).joined(separator: ", ")). "
        s += dueToday.isEmpty ? "Nothing is due today. " : "Due today: \(dueToday.map(\.name).joined(separator: ", ")). "
        if let m = upcomingMilestones.first { s += "Next milestone: \(m.name), \(DateUtil.friendly(m.date))." }
        return s
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.headline).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func taskSection(_ title: String, _ tasks: [PMTask], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header("\(title) (\(tasks.count))")
            if tasks.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            } else {
                ForEach(tasks.prefix(6)) { t in
                    NavigationLink {
                        TaskEditorView(task: t, isNew: false)
                    } label: {
                        TaskRow(task: t)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
                if tasks.count > 6 {
                    Button("Show all in Tasks") { section = .tasks }
                }
            }
        }
    }
}

struct ProjectHealthRow: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        let h = store.health(of: project)
        let pct = Int(store.completion(of: project) * 100)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(Color(hex: project.color)).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(project.name).font(.body.weight(.medium))
                Spacer()
                Text(h.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(h == .critical ? .red : h == .atRisk ? .orange : h == .healthy ? .green : .secondary)
            }
            ProgressView(value: Double(pct), total: 100)
                .tint(Color(hex: project.color))
            Text("\(pct)% complete").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(project.name), \(h.rawValue), \(pct) percent complete")
    }
}

struct BriefingView: View {
    @Environment(\.dismiss) private var dismiss
    let text: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.title3)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Daily Briefing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CalendarView: View {
    @Environment(AppStore.self) private var store
    @State private var date = Date()

    private var dayKey: String { DateUtil.string(from: date) }
    private var tasks: [PMTask] { store.data.tasks.filter { $0.due == dayKey } }
    private var milestones: [Milestone] { store.data.milestones.filter { $0.date == dayKey } }

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .horizontal) {
                // Wide (iPad, unfolded iPhone Duo, landscape): calendar beside the day's items.
                HStack(alignment: .top, spacing: 0) {
                    picker.frame(width: 360).padding()
                    Divider()
                    dayList
                }
                .frame(minWidth: 700)
                // Narrow (iPhone, folded Duo): stacked.
                List {
                    Section { picker }
                    dayContent
                }
            }
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { date = Date(); announce("Today") }
                }
            }
        }
    }

    private var picker: some View {
        DatePicker("Date", selection: $date, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
    }

    private var dayList: some View {
        List { dayContent }
    }

    @ViewBuilder private var dayContent: some View {
        Section(date.formatted(date: .complete, time: .omitted)) {
            if tasks.isEmpty && milestones.isEmpty {
                Text("Nothing scheduled.").foregroundStyle(.secondary)
            }
            ForEach(milestones) { m in
                Label("Milestone: \(m.name)", systemImage: "flag.checkered")
            }
            ForEach(tasks) { t in
                NavigationLink {
                    TaskEditorView(task: t, isNew: false)
                } label: {
                    TaskRow(task: t)
                }
            }
        }
    }
}
