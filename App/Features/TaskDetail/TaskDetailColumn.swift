import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// The detail column: the editor for one task, a bulk-actions summary for several, or an empty state.
struct TaskDetailColumn: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            switch appState.selectedTaskIDs.count {
            case 0:
                ContentUnavailableView(
                    "No Task Selected", systemImage: "checklist",
                    description: Text("Select a task to see its details."))
            case 1:
                TaskDetailLoader(taskID: appState.selectedTaskIDs.first!)
                    .id(appState.selectedTaskIDs.first!)
            default:
                MultipleSelectionView(ids: appState.selectedTaskIDs)
            }
        }
        // The empty and multi-selection states have no form of their own; the column still takes the theme's canvas.
        .themedCanvas()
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

/// Several tasks selected (Mac, iPad): the common actions as buttons, one click each, with everything else in More.
private struct MultipleSelectionView: View {
    let ids: Set<UUID>
    @Environment(AppServices.self) private var services
    @Query(filter: #Predicate<TaskList> { !$0.isArchived }, sort: \TaskList.sortOrder) private var lists: [TaskList]

    var body: some View {
        ContentUnavailableView {
            Label("\(ids.count) Tasks Selected", systemImage: "checklist")
        } description: {
            Text("Apply an action to all of them.")
        } actions: {
            VStack(spacing: 10) {
                Button("Complete", systemImage: "checkmark.circle") { services.toggleCompletion(ids) }
                    .buttonStyle(.borderedProminent)
                HStack {
                    Button(QuickSchedule.today.title, systemImage: QuickSchedule.today.symbolName) {
                        services.schedule(ids, .today)
                    }
                    Button(QuickSchedule.tomorrow.title, systemImage: QuickSchedule.tomorrow.symbolName) {
                        services.schedule(ids, .tomorrow)
                    }
                }
                HStack {
                    Menu("Move to", systemImage: "folder") {
                        Button("Inbox", systemImage: "tray") { services.move(ids, toListWithID: nil) }
                        ForEach(lists) { list in
                            Button(NameIcon.split(list.name).title) { services.move(ids, toListWithID: list.id) }
                        }
                    }
                    Menu("More", systemImage: "ellipsis.circle") { TaskActionsMenu(ids: ids) }
                }
                .menuStyle(.button)
                Button("Delete", systemImage: "trash", role: .destructive) { services.delete(ids) }
            }
            .buttonStyle(.bordered)
            .fixedSize()
        }
    }
}
