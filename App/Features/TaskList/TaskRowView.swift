import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// A compact, read-only row. The full row (completion, swipe actions, metadata) arrives in prompt 06.
struct TaskRowView: View {
    let task: TodoTask
    let today: LocalDay
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(priorityColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                if let metadata {
                    Text(metadata)
                        .font(.caption)
                        .foregroundStyle(isOverdue ? Color.red : .secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var metadata: String? {
        var parts: [String] = []
        if let due = DueText.summary(for: task, today: today, calendar: appState.calendar) { parts.append(due) }
        if task.isRepeating { parts.append("↻") }
        if let list = task.list { parts.append(NameIcon.split(list.name).title) }
        let subtasks = task.subtasks ?? []
        if !subtasks.isEmpty { parts.append("\(subtasks.count { $0.isCompleted })/\(subtasks.count)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var isOverdue: Bool {
        guard !task.isCompleted, let day = task.dueLocalDay else { return false }
        return LogicalDay.isOverdue(day, today: today)
    }

    private var priorityColor: Color {
        switch task.priorityLevel {
        case .high: .red
        case .medium: .orange
        case .low: .blue
        case .none: .secondary
        }
    }
}
