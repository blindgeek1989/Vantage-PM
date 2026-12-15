import Foundation
import SwiftUI

// These types mirror the JSON written by the desktop (Electron) app,
// so a data export from one can be imported by the other.

struct TaskStatus: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var color: String

    static let builtIn: [TaskStatus] = [
        TaskStatus(id: "todo", name: "To Do", color: "#1547C8"),
        TaskStatus(id: "inprogress", name: "In Progress", color: "#7A4700"),
        TaskStatus(id: "done", name: "Done", color: "#0A6B3C"),
    ]
}

enum Priority: String, Codable, CaseIterable, Identifiable {
    case high, medium, low
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var sortRank: Int { switch self { case .high: 0; case .medium: 1; case .low: 2 } }
    var color: Color { switch self { case .high: .red; case .medium: .orange; case .low: .gray } }
    var symbol: String { switch self { case .high: "exclamationmark.3"; case .medium: "exclamationmark.2"; case .low: "exclamationmark" } }
}

enum Recurrence: String, Codable, CaseIterable, Identifiable {
    case none, daily, weekly, monthly
    var id: String { rawValue }
    var label: String { self == .none ? "Does not repeat" : rawValue.capitalized }
}

struct Comment: Codable, Hashable, Identifiable {
    var author: String
    var text: String
    var timestamp: String
    var id: String { timestamp + author + text }
}

struct Attachment: Codable, Hashable, Identifiable {
    var name: String
    var url: String
    var id: String { name + url }
}

struct TimeEntry: Codable, Hashable, Identifiable {
    var person: String
    var hours: Double
    var note: String
    var date: String
    var id: String { date + person + String(hours) }
}

struct PMTask: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var desc: String = ""
    var assignee: String = ""
    var priority: Priority = .medium
    var status: String = "todo"
    var due: String = DateUtil.string(from: Date())
    var progress: Int = 0
    var projectId: Int?
    var recur: Recurrence = .none
    var colorLabel: String = ""
    var comments: [Comment] = []
    var attachments: [Attachment] = []
    var dependencies: [Int] = []
    var timeLog: [TimeEntry] = []
    var pinned: Bool = false
    var createdAt: String?

    init(id: Int, name: String) {
        self.id = id
        self.name = name
        self.createdAt = ISO.now()
    }

    enum CodingKeys: String, CodingKey {
        case id, name, desc, assignee, priority, status, due, progress, projectId, recur, colorLabel
        case comments, attachments, dependencies, timeLog, pinned, createdAt
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        assignee = try c.decodeIfPresent(String.self, forKey: .assignee) ?? ""
        priority = (try? c.decodeIfPresent(Priority.self, forKey: .priority)) ?? .medium
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "todo"
        due = try c.decodeIfPresent(String.self, forKey: .due) ?? DateUtil.string(from: Date())
        if let p = try? c.decodeIfPresent(Int.self, forKey: .progress) { progress = p }
        else if let p = try? c.decodeIfPresent(Double.self, forKey: .progress) { progress = Int(p) }
        projectId = try? c.decodeIfPresent(Int.self, forKey: .projectId)
        recur = (try? c.decodeIfPresent(Recurrence.self, forKey: .recur)) ?? .none
        colorLabel = try c.decodeIfPresent(String.self, forKey: .colorLabel) ?? ""
        comments = (try? c.decodeIfPresent([Comment].self, forKey: .comments)) ?? []
        attachments = (try? c.decodeIfPresent([Attachment].self, forKey: .attachments)) ?? []
        dependencies = (try? c.decodeIfPresent([Int].self, forKey: .dependencies)) ?? []
        timeLog = (try? c.decodeIfPresent([TimeEntry].self, forKey: .timeLog)) ?? []
        pinned = (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? false
        createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
    }

    var dueDate: Date { DateUtil.date(from: due) ?? Date() }
    var isDone: Bool { status == "done" }
    var isOverdue: Bool { !isDone && dueDate < DateUtil.startOfToday }
    var isDueToday: Bool { !isDone && Calendar.current.isDateInToday(dueDate) }
    var totalHours: Double { timeLog.reduce(0) { $0 + $1.hours } }
}

struct Member: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var email: String = ""
    var role: String = ""
    var dept: String = ""
    var photo: String = ""

    init(id: Int, name: String, email: String = "", role: String = "", dept: String = "") {
        self.id = id; self.name = name; self.email = email; self.role = role; self.dept = dept
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
        dept = try c.decodeIfPresent(String.self, forKey: .dept) ?? ""
        photo = try c.decodeIfPresent(String.self, forKey: .photo) ?? ""
    }

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

struct Project: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var desc: String = ""
    var color: String = "#1547C8"

    init(id: Int, name: String, desc: String = "", color: String = "#1547C8") {
        self.id = id; self.name = name; self.desc = desc; self.color = color
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#1547C8"
    }
}

struct Milestone: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var date: String
    var projectId: Int?
    var desc: String = ""

    init(id: Int, name: String, date: String, projectId: Int?, desc: String = "") {
        self.id = id; self.name = name; self.date = date; self.projectId = projectId; self.desc = desc
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? DateUtil.string(from: Date())
        projectId = try? c.decodeIfPresent(Int.self, forKey: .projectId)
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
    }

    var dateValue: Date { DateUtil.date(from: date) ?? Date() }
}

struct ActivityEntry: Codable, Hashable, Identifiable {
    var timestamp: String
    var text: String
    var icon: String?
    var id: String { timestamp + text }
}

struct Note: Codable, Hashable, Identifiable {
    var author: String
    var text: String
    var timestamp: String
    var id: String { timestamp + author }
}

enum AuditStatus: String, Codable, CaseIterable, Identifiable {
    case pass, fail, review, na
    var id: String { rawValue }
    var label: String {
        switch self { case .pass: "Pass"; case .fail: "Fail"; case .review: "Needs Review"; case .na: "Not Applicable" }
    }
    var symbol: String {
        switch self {
        case .pass: "checkmark.circle.fill"; case .fail: "xmark.circle.fill"
        case .review: "questionmark.circle.fill"; case .na: "minus.circle.fill"
        }
    }
    var color: Color { switch self { case .pass: .green; case .fail: .red; case .review: .orange; case .na: .gray } }
}

struct AuditResult: Codable, Hashable {
    var status: AuditStatus?
    var note: String?

    init(status: AuditStatus? = nil, note: String? = nil) { self.status = status; self.note = note }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        status = try? c.decodeIfPresent(AuditStatus.self, forKey: .status)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }
}

/// Any JSON value. Used to carry fields this app doesn't use yet (templates,
/// filter presets, persona, ...) so syncing never erases what the web app saved.
enum JSONValue: Codable, Hashable {
    case string(String), number(Double), bool(Bool), null
    case array([JSONValue]), object([String: JSONValue])

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// The whole data file. Matches the desktop/web app's save format.
struct AppData: Codable, Equatable {
    var tasks: [PMTask] = []
    var members: [Member] = []
    var projects: [Project] = []
    var milestones: [Milestone] = []
    var activityLog: [ActivityEntry] = []
    var auditResults: [String: AuditResult] = [:]
    var customStatuses: [TaskStatus] = []
    var projectNotes: [String: [Note]] = [:]
    var appMode: String?
    /// Fields from other versions of VantagePM that this app passes through untouched.
    var extras: [String: JSONValue] = [:]

    private static let known: Set<String> = [
        "tasks", "members", "projects", "milestones", "activityLog",
        "auditResults", "customStatuses", "projectNotes", "appMode",
    ]

    init() {}

    var isEmpty: Bool { tasks.isEmpty && projects.isEmpty && members.isEmpty && milestones.isEmpty }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        func get<T: Decodable>(_ k: String, _ t: T.Type) -> T? { try? c.decodeIfPresent(t, forKey: AnyKey(k)) }
        tasks = get("tasks", [PMTask].self) ?? []
        members = get("members", [Member].self) ?? []
        projects = get("projects", [Project].self) ?? []
        milestones = get("milestones", [Milestone].self) ?? []
        activityLog = get("activityLog", [ActivityEntry].self) ?? []
        auditResults = get("auditResults", [String: AuditResult].self) ?? [:]
        customStatuses = get("customStatuses", [TaskStatus].self) ?? []
        projectNotes = get("projectNotes", [String: [Note]].self) ?? [:]
        appMode = get("appMode", String.self)
        for key in c.allKeys where !Self.known.contains(key.stringValue) {
            if let v = try? c.decode(JSONValue.self, forKey: key) { extras[key.stringValue] = v }
        }
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: AnyKey.self)
        for (k, v) in extras where !Self.known.contains(k) { try c.encode(v, forKey: AnyKey(k)) }
        try c.encode(tasks, forKey: AnyKey("tasks"))
        try c.encode(members, forKey: AnyKey("members"))
        try c.encode(projects, forKey: AnyKey("projects"))
        try c.encode(milestones, forKey: AnyKey("milestones"))
        try c.encode(activityLog, forKey: AnyKey("activityLog"))
        try c.encode(auditResults, forKey: AnyKey("auditResults"))
        try c.encode(customStatuses, forKey: AnyKey("customStatuses"))
        try c.encode(projectNotes, forKey: AnyKey("projectNotes"))
        try c.encodeIfPresent(appMode, forKey: AnyKey("appMode"))
    }
}

// MARK: - Helpers

enum DateUtil {
    static let ymd: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func string(from date: Date) -> String { ymd.string(from: date) }
    static func date(from s: String) -> Date? { ymd.date(from: String(s.prefix(10))) }
    static var startOfToday: Date { Calendar.current.startOfDay(for: Date()) }
    static func offset(_ days: Int) -> String {
        string(from: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date())
    }
    static func friendly(_ s: String) -> String {
        guard let d = date(from: s) else { return s }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(date: .abbreviated, time: .omitted)
    }
}

enum ISO {
    static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static func now() -> String { formatter.string(from: Date()) }
    static func date(_ s: String) -> Date? {
        formatter.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
    static func friendly(_ s: String) -> String {
        guard let d = date(s) else { return s }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count == 6 {
            self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        } else {
            self = .accentColor
        }
    }
}

/// Rounds elapsed time up to the next 15 minutes, as the desktop timer does.
func roundTo15Minutes(_ seconds: TimeInterval) -> Double {
    guard seconds > 0 else { return 0 }
    return (seconds / 60 / 15).rounded(.up) * 0.25
}

func formatHours(_ h: Double) -> String {
    let n = NumberFormatter()
    n.maximumFractionDigits = 2
    n.minimumFractionDigits = 0
    let value = n.string(from: NSNumber(value: h)) ?? "\(h)"
    return h == 1 ? "1 hour" : "\(value) hours"
}
