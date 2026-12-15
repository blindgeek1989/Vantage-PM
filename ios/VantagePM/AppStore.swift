import Foundation
import SwiftUI
import Observation

/// Speaks a message with VoiceOver (the iOS equivalent of the desktop app's announce()).
@MainActor
func announce(_ message: String) {
    AccessibilityNotification.Announcement(message).post()
}

@MainActor
@Observable
final class AppStore {
    var data = AppData()

    // Task timer (one running at a time, like the desktop app)
    var timerTaskId: Int?
    var timerStart: Date?

    private var undoSnapshot: (label: String, data: AppData)?
    var undoLabel: String? { undoSnapshot?.label }

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("vantagepm-data.json")
    }()
    private var saveTask: Task<Void, Never>?

    /// Called whenever the person changes data on this device (cloud sync listens).
    var onLocalChange: (() -> Void)?

    /// True while the data is still the untouched sample set, so signing in
    /// can replace it with cloud data without asking.
    var isUntouchedSampleData: Bool {
        get { UserDefaults.standard.bool(forKey: "dataIsUntouchedSample") }
        set { UserDefaults.standard.set(newValue, forKey: "dataIsUntouchedSample") }
    }

    init(preview: Bool = false) {
        if preview { seedSampleData(); return }
        load()
    }

    // MARK: Persistence

    func load() {
        if let raw = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppData.self, from: raw) {
            data = decoded
        } else {
            seedSampleData()
            isUntouchedSampleData = true
            saveNow()
        }
    }

    func scheduleSave() {
        isUntouchedSampleData = false
        onLocalChange?()
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(data).write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            print("Save failed: \(error)")
        }
    }

    /// Replaces local data with the copy from the cloud (does not echo it back).
    func applyRemote(_ remote: AppData) {
        data = remote
        isUntouchedSampleData = false
        if let id = timerTaskId, task(id) == nil { timerTaskId = nil; timerStart = nil }
        saveNow()
    }

    func exportJSON() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(data)) ?? Data()
    }

    func importJSON(_ raw: Data) throws {
        let decoded = try JSONDecoder().decode(AppData.self, from: raw)
        snapshot("Import")
        data = decoded
        log("Data imported")
        scheduleSave()
    }

    func deleteAllData() {
        snapshot("Delete all data")
        data = AppData()
        scheduleSave()
    }

    func resetToSampleData() {
        snapshot("Load sample data")
        seedSampleData()
        scheduleSave()
        isUntouchedSampleData = true
    }

    // MARK: Undo

    private func snapshot(_ label: String) { undoSnapshot = (label, data) }

    func undo() {
        guard let s = undoSnapshot else { return }
        data = s.data
        undoSnapshot = nil
        scheduleSave()
        announce("Undid \(s.label).")
    }

    // MARK: Activity

    func log(_ text: String, icon: String = "📋") {
        data.activityLog.append(ActivityEntry(timestamp: ISO.now(), text: text, icon: icon))
        if data.activityLog.count > 500 { data.activityLog.removeFirst(data.activityLog.count - 500) }
    }

    // MARK: Lookups

    var statuses: [TaskStatus] { TaskStatus.builtIn + data.customStatuses }
    func statusName(_ id: String) -> String { statuses.first { $0.id == id }?.name ?? id }
    func statusColor(_ id: String) -> Color { Color(hex: statuses.first { $0.id == id }?.color ?? "#666666") }
    func project(_ id: Int?) -> Project? { id.flatMap { pid in data.projects.first { $0.id == pid } } }
    func task(_ id: Int) -> PMTask? { data.tasks.first { $0.id == id } }

    private func nextId<T>(_ items: [T], _ key: (T) -> Int) -> Int { max(10, (items.map(key).max() ?? 0) + 1) }

    // MARK: Tasks

    func newTask() -> PMTask { PMTask(id: nextId(data.tasks, \.id), name: "") }

    func upsert(_ task: PMTask) {
        if let i = data.tasks.firstIndex(where: { $0.id == task.id }) {
            data.tasks[i] = task
            log("Task \"\(task.name)\" updated", icon: "✏️")
        } else {
            data.tasks.append(task)
            log("Task \"\(task.name)\" created", icon: "➕")
        }
        scheduleSave()
    }

    func deleteTask(_ task: PMTask) {
        snapshot("delete task \(task.name)")
        data.tasks.removeAll { $0.id == task.id }
        for i in data.tasks.indices { data.tasks[i].dependencies.removeAll { $0 == task.id } }
        if timerTaskId == task.id { timerTaskId = nil; timerStart = nil }
        log("Task \"\(task.name)\" deleted", icon: "🗑️")
        scheduleSave()
        announce("Task \(task.name) deleted.")
    }

    func setStatus(_ task: PMTask, _ status: String) {
        guard let i = data.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let wasDone = data.tasks[i].isDone
        data.tasks[i].status = status
        if status == "done" {
            data.tasks[i].progress = 100
            if !wasDone { spawnRecurrence(of: data.tasks[i]) }
        }
        log("Task \"\(task.name)\" moved to \(statusName(status))", icon: "🔄")
        scheduleSave()
        announce("\(task.name): \(statusName(status)).")
    }

    func toggleDone(_ task: PMTask) {
        setStatus(task, task.isDone ? "todo" : "done")
    }

    func togglePin(_ task: PMTask) {
        guard let i = data.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        data.tasks[i].pinned.toggle()
        scheduleSave()
        announce(data.tasks[i].pinned ? "Pinned \(task.name)." : "Unpinned \(task.name).")
    }

    /// When a recurring task is completed, create its next occurrence (same rule as desktop).
    private func spawnRecurrence(of t: PMTask) {
        guard t.recur != .none else { return }
        let comp: Calendar.Component = t.recur == .daily ? .day : t.recur == .weekly ? .weekOfYear : .month
        guard let next = Calendar.current.date(byAdding: comp, value: 1, to: t.dueDate) else { return }
        var n = t
        n.id = nextId(data.tasks, \.id)
        n.status = "todo"
        n.progress = 0
        n.due = DateUtil.string(from: next)
        n.comments = []
        n.timeLog = []
        n.createdAt = ISO.now()
        data.tasks.append(n)
        log("Recurring task \"\(t.name)\" scheduled for \(DateUtil.friendly(n.due))", icon: "🔁")
    }

    func taskAgeDays(_ t: PMTask) -> Int? {
        guard let c = t.createdAt, let d = ISO.date(c) else { return nil }
        return Calendar.current.dateComponents([.day], from: d, to: Date()).day
    }

    // MARK: Timer

    func startTimer(_ task: PMTask) {
        if timerTaskId != nil { stopTimer(person: "") }
        timerTaskId = task.id
        timerStart = Date()
        announce("Timer started for \(task.name).")
    }

    /// Stops the timer and logs the time, rounded up to the next 15 minutes.
    @discardableResult
    func stopTimer(person: String) -> Double {
        guard let id = timerTaskId, let start = timerStart,
              let i = data.tasks.firstIndex(where: { $0.id == id }) else {
            timerTaskId = nil; timerStart = nil; return 0
        }
        let hours = roundTo15Minutes(Date().timeIntervalSince(start))
        if hours > 0 {
            data.tasks[i].timeLog.append(TimeEntry(person: person.isEmpty ? "Me" : person, hours: hours, note: "Timer", date: ISO.now()))
            log("Logged \(formatHours(hours)) on \"\(data.tasks[i].name)\"", icon: "⏱️")
        }
        timerTaskId = nil
        timerStart = nil
        scheduleSave()
        announce("Timer stopped. Logged \(formatHours(hours)) on \(data.tasks[i].name).")
        return hours
    }

    // MARK: Projects, milestones, members, notes

    func newProject() -> Project { Project(id: nextId(data.projects, \.id), name: "") }

    func upsert(_ p: Project) {
        if let i = data.projects.firstIndex(where: { $0.id == p.id }) { data.projects[i] = p }
        else { data.projects.append(p); log("Project \"\(p.name)\" created", icon: "📁") }
        scheduleSave()
    }

    func deleteProject(_ p: Project) {
        snapshot("delete project \(p.name)")
        data.projects.removeAll { $0.id == p.id }
        for i in data.tasks.indices where data.tasks[i].projectId == p.id { data.tasks[i].projectId = nil }
        for i in data.milestones.indices where data.milestones[i].projectId == p.id { data.milestones[i].projectId = nil }
        log("Project \"\(p.name)\" deleted", icon: "🗑️")
        scheduleSave()
        announce("Project \(p.name) deleted.")
    }

    func newMilestone(projectId: Int?) -> Milestone {
        Milestone(id: nextId(data.milestones, \.id), name: "", date: DateUtil.offset(14), projectId: projectId)
    }

    func upsert(_ m: Milestone) {
        if let i = data.milestones.firstIndex(where: { $0.id == m.id }) { data.milestones[i] = m }
        else { data.milestones.append(m); log("Milestone \"\(m.name)\" added", icon: "🏁") }
        scheduleSave()
    }

    func deleteMilestone(_ m: Milestone) {
        snapshot("delete milestone \(m.name)")
        data.milestones.removeAll { $0.id == m.id }
        scheduleSave()
        announce("Milestone \(m.name) deleted.")
    }

    func newMember() -> Member { Member(id: nextId(data.members, \.id), name: "") }

    func upsert(_ m: Member) {
        if let i = data.members.firstIndex(where: { $0.id == m.id }) { data.members[i] = m }
        else { data.members.append(m); log("Member \"\(m.name)\" added", icon: "👤") }
        scheduleSave()
    }

    func deleteMember(_ m: Member) {
        snapshot("remove \(m.name)")
        data.members.removeAll { $0.id == m.id }
        scheduleSave()
        announce("\(m.name) removed from the team.")
    }

    func openCount(for member: Member) -> Int {
        data.tasks.filter { $0.assignee == member.name && !$0.isDone }.count
    }

    func notes(for p: Project) -> [Note] { data.projectNotes[String(p.id)] ?? [] }

    func addNote(_ text: String, author: String, to p: Project) {
        data.projectNotes[String(p.id), default: []].append(Note(author: author, text: text, timestamp: ISO.now()))
        log("Note added to \"\(p.name)\"", icon: "🗒️")
        scheduleSave()
        announce("Note added.")
    }

    // MARK: Custom statuses

    func addStatus(name: String, color: String) {
        let id = "custom\(Int(Date().timeIntervalSince1970))"
        data.customStatuses.append(TaskStatus(id: id, name: name, color: color))
        scheduleSave()
    }

    func deleteStatus(_ s: TaskStatus) {
        data.customStatuses.removeAll { $0.id == s.id }
        for i in data.tasks.indices where data.tasks[i].status == s.id { data.tasks[i].status = "todo" }
        scheduleSave()
    }

    // MARK: Audit

    func setAudit(_ id: String, status: AuditStatus?) {
        var r = data.auditResults[id] ?? AuditResult()
        r.status = status
        data.auditResults[id] = r
        scheduleSave()
        announce("\(id): \(status?.label ?? "Not set").")
    }

    func setAuditNote(_ id: String, note: String) {
        var r = data.auditResults[id] ?? AuditResult()
        r.note = note.isEmpty ? nil : note
        data.auditResults[id] = r
        scheduleSave()
    }

    // MARK: Health

    enum Health: String { case healthy = "Healthy", atRisk = "At Risk", critical = "Critical", empty = "No Tasks" }

    func health(of p: Project) -> Health {
        let ts = data.tasks.filter { $0.projectId == p.id }
        guard !ts.isEmpty else { return .empty }
        let overdue = ts.filter(\.isOverdue).count
        let ratio = Double(overdue) / Double(ts.count)
        if ratio >= 0.3 { return .critical }
        if overdue > 0 { return .atRisk }
        return .healthy
    }

    func completion(of p: Project) -> Double {
        let ts = data.tasks.filter { $0.projectId == p.id }
        guard !ts.isEmpty else { return 0 }
        return Double(ts.filter(\.isDone).count) / Double(ts.count)
    }

    // MARK: Sample data

    func seedSampleData() {
        var d = AppData()
        d.projects = [
            Project(id: 10, name: "Client Website Audit", desc: "WCAG 2.2 AA accessibility audit", color: "#1547C8"),
            Project(id: 11, name: "Mobile App Remediation", desc: "Fix accessibility issues in the mobile app", color: "#7A4700"),
            Project(id: 12, name: "Design System", desc: "Accessible component library", color: "#0A6B3C"),
        ]
        d.members = [
            Member(id: 10, name: "Alex Rivera", email: "alex@example.com", role: "Accessibility Lead", dept: "Accessibility"),
            Member(id: 11, name: "Jordan Lee", email: "jordan@example.com", role: "Developer", dept: "Engineering"),
            Member(id: 12, name: "Sam Patel", email: "sam@example.com", role: "Designer", dept: "Design"),
        ]
        func t(_ id: Int, _ name: String, _ pid: Int, _ who: String, _ pri: Priority, _ status: String, _ due: Int, _ prog: Int) -> PMTask {
            var x = PMTask(id: id, name: name)
            x.projectId = pid; x.assignee = who; x.priority = pri; x.status = status
            x.due = DateUtil.offset(due); x.progress = prog
            return x
        }
        d.tasks = [
            t(10, "Run automated scan of home page", 10, "Alex Rivera", .high, "done", -3, 100),
            t(11, "Screen reader test checkout flow", 10, "Alex Rivera", .high, "inprogress", 0, 40),
            t(12, "Write audit findings report", 10, "Alex Rivera", .medium, "todo", 7, 0),
            t(13, "Fix missing button labels", 11, "Jordan Lee", .high, "inprogress", -1, 60),
            t(14, "Support Dynamic Type in settings", 11, "Jordan Lee", .medium, "todo", 3, 0),
            t(15, "Review color contrast tokens", 12, "Sam Patel", .medium, "todo", 5, 20),
            t(16, "Document focus order guidelines", 12, "Sam Patel", .low, "todo", 12, 0),
        ]
        d.tasks[1].comments = [Comment(author: "Alex Rivera", text: "Coupon field has no label.", timestamp: ISO.now())]
        d.tasks[0].timeLog = [TimeEntry(person: "Alex Rivera", hours: 1.5, note: "Scan and triage", date: ISO.now())]
        d.milestones = [
            Milestone(id: 10, name: "Audit Report Delivery", date: DateUtil.offset(21), projectId: 10, desc: "Final WCAG 2.2 audit report delivered"),
            Milestone(id: 11, name: "Mobile v2.1 Launch", date: DateUtil.offset(10), projectId: 11, desc: "First accessible mobile release"),
            Milestone(id: 12, name: "Design System v3.0", date: DateUtil.offset(28), projectId: 12, desc: "WCAG-compliant component library"),
        ]
        d.auditResults = ["1.1.1": AuditResult(status: .fail, note: "Hero image has no alt text"), "1.4.3": AuditResult(status: .pass)]
        d.activityLog = [ActivityEntry(timestamp: ISO.now(), text: "Sample data loaded", icon: "✨")]
        data = d
    }
}
