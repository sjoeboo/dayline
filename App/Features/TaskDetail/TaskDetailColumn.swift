import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// The detail column: the editor for one task, a bulk-actions summary for several, or an empty state.
struct TaskDetailColumn: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        switch appState.selectedTaskIDs.count {
        case 0:
            ContentUnavailableView(
                "No Task Selected", systemImage: "checklist", description: Text("Select a task to see its details."))
        case 1:
            TaskDetailLoader(taskID: appState.selectedTaskIDs.first!)
                .id(appState.selectedTaskIDs.first!)
        default:
            MultipleSelectionView(ids: appState.selectedTaskIDs)
        }
    }
}

private struct TaskDetailLoader: View {
    @Query private var matches: [TodoTask]

    init(taskID: UUID) {
        _matches = Query(filter: #Predicate<TodoTask> { $0.id == taskID })
    }

    var body: some View {
        if let task = matches.first {
            TaskDetailView(task: task)
        } else {
            ContentUnavailableView("Task Not Found", systemImage: "questionmark.circle")
        }
    }
}

private struct MultipleSelectionView: View {
    let ids: Set<UUID>

    var body: some View {
        ContentUnavailableView {
            Label("\(ids.count) Tasks Selected", systemImage: "checklist")
        } description: {
            Text("Apply an action to all of them.")
        } actions: {
            Menu("Actions") { TaskActionsMenu(ids: ids) }
                .menuStyle(.button)
                .buttonStyle(.borderedProminent)
                .fixedSize()
        }
    }
}
