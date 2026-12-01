import DaylineCore
import DaylineModels
import SwiftUI

/// Checklist: Return adds the next subtask below, Backspace on an empty one deletes it, drag to reorder.
struct SubtaskEditor: View {
    let task: TodoTask
    var focus: FocusState<DetailField?>.Binding
    @Environment(AppServices.self) private var services
    @State private var newTitle = ""

    var body: some View {
        Section {
            let subtasks = task.orderedSubtasks
            ForEach(subtasks) { subtask in
                HStack(spacing: 10) {
                    Button {
                        services.perform("Toggle subtask") {
                            try services.tasks.setSubtask(subtask, completed: !subtask.isCompleted)
                        }
                    } label: {
                        Image(systemName: subtask.isCompleted ? "checkmark.circle.fill" : "circle")
                            // The app tint, not `Color.accentColor` (the system accent on macOS).
                            .foregroundStyle(subtask.isCompleted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(subtask.isCompleted ? "Mark Incomplete" : "Complete")
                    TextField("Subtask", text: title(of: subtask), prompt: Text("Subtask"))
                        .labelsHidden()
                        .strikethrough(subtask.isCompleted)
                        .foregroundStyle(subtask.isCompleted ? .secondary : .primary)
                        .focused(focus, equals: .subtask(subtask.id))
                        .onSubmit { insert(after: subtask) }
                        .onKeyPress(keys: [.delete], phases: .down) { _ in
                            guard subtask.title.isEmpty else { return .ignored }
                            remove(subtask, in: subtasks)
                            return .handled
                        }
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { remove(subtask, in: subtasks) }
                }
            }
            .onMove { source, destination in
                guard let from = source.first else { return }
                let index = from < destination ? destination - 1 : destination
                services.perform("Reorder subtask") {
                    try services.tasks.reorderSubtask(subtasks[from], to: index, in: subtasks)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "plus.circle").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Add Subtask", text: $newTitle, prompt: Text("Add Subtask"))
                    .labelsHidden()
                    .focused(focus, equals: .newSubtask)
                    .onSubmit(addAtEnd)
            }
        } header: {
            HStack {
                Text("Subtasks")
                Spacer()
                let subtasks = task.subtasks ?? []
                if subtasks.contains(where: { !$0.isCompleted }) {
                    Button("Complete All") {
                        services.perform("Complete all subtasks") { try services.tasks.completeAllSubtasks(of: task) }
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func title(of subtask: Subtask) -> Binding<String> {
        Binding(
            get: { subtask.title },
            set: { value in
                services.perform("Rename subtask") { try services.tasks.updateSubtask(subtask) { $0.title = value } }
            })
    }

    private func insert(after subtask: Subtask) {
        services.perform("Add subtask") {
            let next = try services.tasks.addSubtask("", to: task, after: subtask)
            focus.wrappedValue = .subtask(next.id)
        }
    }

    private func addAtEnd() {
        let trimmed = newTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        services.perform("Add subtask") { try services.tasks.addSubtask(trimmed, to: task) }
        newTitle = ""
        focus.wrappedValue = .newSubtask
    }

    private func remove(_ subtask: Subtask, in subtasks: [Subtask]) {
        let index = subtasks.firstIndex { $0 === subtask } ?? 0
        let previous = index > 0 ? subtasks[index - 1] : nil
        services.perform("Delete subtask") { try services.tasks.deleteSubtask(subtask) }
        focus.wrappedValue = previous.map { .subtask($0.id) } ?? .newSubtask
    }
}
