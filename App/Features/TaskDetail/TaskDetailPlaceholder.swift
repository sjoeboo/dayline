import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// The detail column until the real editor lands (prompt 06): a read-only summary of the selected task.
struct TaskDetailPlaceholder: View {
    let taskID: UUID?

    var body: some View {
        if let taskID {
            TaskSummary(taskID: taskID)
        } else {
            ContentUnavailableView(
                "No Task Selected", systemImage: "checklist", description: Text("Select a task to see its details."))
        }
    }
}

private struct TaskSummary: View {
    @Query private var matches: [TodoTask]
    @Environment(AppState.self) private var appState

    init(taskID: UUID) {
        _matches = Query(filter: #Predicate<TodoTask> { $0.id == taskID })
    }

    var body: some View {
        if let task = matches.first {
            Form {
                Section {
                    Text(task.title).font(.title2.bold())
                    if !task.notesMarkdown.isEmpty {
                        Text(LocalizedStringKey(task.notesMarkdown))
                    }
                }
                Section {
                    LabeledContent("List", value: task.list.map(\.name) ?? String(localized: "Inbox"))
                    LabeledContent(
                        "Due",
                        value: DueText.summary(for: task, today: appState.today, calendar: appState.calendar) ?? "—")
                    if let rule = task.recurrenceRule {
                        LabeledContent(
                            "Repeats",
                            value: RecurrenceFormatter.summary(
                                for: rule, anchor: task.dueLocalDay, calendar: appState.calendar))
                    }
                    if !task.orderedTags.isEmpty {
                        LabeledContent("Tags", value: task.orderedTags.map { "@\($0.name)" }.joined(separator: " "))
                    }
                }
                if !task.orderedSubtasks.isEmpty {
                    Section("Subtasks") {
                        ForEach(task.orderedSubtasks) { subtask in
                            Label(subtask.title, systemImage: subtask.isCompleted ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(task.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            ContentUnavailableView("Task Not Found", systemImage: "questionmark.circle")
        }
    }
}
