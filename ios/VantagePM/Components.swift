import SwiftUI

struct StatusBadge: View {
    @Environment(AppStore.self) private var store
    let status: String

    var body: some View {
        Text(store.statusName(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(.white)
            .background(store.statusColor(status), in: Capsule())
            .fixedSize()
    }
}

struct PriorityBadge: View {
    let priority: Priority

    var body: some View {
        Text("\(Image(systemName: priority.symbol)) \(priority.label)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(priority.color)
            .lineLimit(1)
            .fixedSize()
    }
}

/// One task in a list. VoiceOver reads it as a single item with a full description,
/// and offers Mark Done, Pin, and Timer as actions (swipe up or down to choose).
struct TaskRow: View {
    @Environment(AppStore.self) private var store
    @AppStorage("agingThresholdDays") private var agingDays = 5
    let task: PMTask

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                store.toggleDone(task)
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.isDone ? Color.green : Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if task.pinned {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.orange)
                    }
                    Text(task.name)
                        .font(.body.weight(.medium))
                        .strikethrough(task.isDone)
                        .foregroundStyle(task.isDone ? .secondary : .primary)
                }
                HStack(spacing: 8) {
                    StatusBadge(status: task.status)
                    PriorityBadge(priority: task.priority)
                    if store.timerTaskId == task.id {
                        Image(systemName: "timer").foregroundStyle(.orange)
                    }
                }
                if let p = store.project(task.projectId) {
                    Text(p.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(metaLine)
                    .font(.caption)
                    .foregroundStyle(task.isOverdue ? .red : .secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: task.isDone ? "Mark not done" : "Mark done") { store.toggleDone(task) }
        .accessibilityAction(named: task.pinned ? "Unpin" : "Pin") { store.togglePin(task) }
        .accessibilityAction(named: store.timerTaskId == task.id ? "Stop timer" : "Start timer") {
            if store.timerTaskId == task.id { store.stopTimer(person: UserDefaults.standard.string(forKey: "userName") ?? "") }
            else { store.startTimer(task) }
        }
    }

    private var metaLine: String {
        var parts = [(task.isOverdue ? "Overdue · " : "") + DateUtil.friendly(task.due)]
        if !task.assignee.isEmpty { parts.append(task.assignee) }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [task.name]
        if task.pinned { parts.append("pinned") }
        parts.append(store.statusName(task.status))
        parts.append("\(task.priority.label) priority")
        if task.isOverdue { parts.append("overdue, was due \(DateUtil.friendly(task.due))") }
        else { parts.append("due \(DateUtil.friendly(task.due))") }
        if !task.assignee.isEmpty { parts.append("assigned to \(task.assignee)") }
        if let p = store.project(task.projectId) { parts.append("project \(p.name)") }
        if task.progress > 0 && !task.isDone { parts.append("\(task.progress) percent complete") }
        if let age = store.taskAgeDays(task), !task.isDone, age >= agingDays { parts.append("aging, \(age) days old") }
        if store.timerTaskId == task.id { parts.append("timer running") }
        return parts.joined(separator: ", ")
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(value)
                .font(.title.bold())
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// A Yes/No confirmation shared by every delete action, honoring the
/// "Confirm before deleting" setting.
struct DeleteConfirmation: ViewModifier {
    @AppStorage("confirmOnDelete") private var confirmOnDelete = true
    @Binding var pending: String?
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                "Delete \(pending ?? "")?",
                isPresented: Binding(get: { pending != nil && confirmOnDelete }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { action(); pending = nil }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("You can undo this from the Undo button right after.")
            }
            .onChange(of: pending) { _, new in
                if new != nil && !confirmOnDelete { action(); pending = nil }
            }
    }
}

extension View {
    func confirmDelete(_ pending: Binding<String?>, action: @escaping () -> Void) -> some View {
        modifier(DeleteConfirmation(pending: pending, action: action))
    }
}

struct UndoButton: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let label = store.undoLabel {
            Button {
                store.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .accessibilityHint("Undoes \(label)")
        }
    }
}
