import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// The actions for one or more tasks: context menus, the iPhone edit-mode bar and the multi-selection detail.
struct TaskActionsMenu: View {
    let ids: Set<UUID>
    @Environment(AppServices.self) private var services
    @Environment(AppState.self) private var appState
    @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]
    @Query(sort: \Tag.sortOrder) private var tags: [Tag]

    var body: some View {
        if !ids.isEmpty {
            Button("Complete", systemImage: "checkmark.circle") { services.toggleCompletion(ids) }
            Section("Schedule") {
                ForEach(QuickSchedule.menuChoices) { choice in
                    Button(choice.title, systemImage: choice.symbolName) { services.schedule(ids, choice) }
                }
                Button("Schedule…", systemImage: "calendar") {
                    appState.scheduleRequest = ScheduleRequest(taskIDs: ids)
                }
            }
            Menu("Priority", systemImage: "flag") {
                ForEach(Priority.allCases.reversed(), id: \.self) { priority in
                    Button(priority.label, systemImage: priority.symbolName) { services.setPriority(ids, priority) }
                }
            }
            Menu("Move to", systemImage: "folder") {
                Button("Inbox", systemImage: "tray") { services.move(ids, toListWithID: nil) }
                ForEach(lists.filter { !$0.isArchived }) { list in
                    Button(NameIcon.split(list.name).title) { services.move(ids, toListWithID: list.id) }
                }
            }
            if !tags.isEmpty {
                Menu("Tags", systemImage: "tag") {
                    ForEach(tags) { tag in
                        let selected = services.tasks(withIDs: ids).allSatisfy { $0.hasTag(tag) }
                        Button {
                            services.toggleTag(tag, on: ids)
                        } label: {
                            if selected {
                                Label("@\(tag.name)", systemImage: "checkmark")
                            } else {
                                Text("@\(tag.name)")
                            }
                        }
                    }
                }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { services.duplicate(ids) }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { services.delete(ids) }
        }
    }
}

#if os(iOS)
    /// The iPhone/iPad edit-mode bottom bar: the common bulk actions as direct controls, the rest under "More".
    /// A checklist (D42) has no dates or priorities to set, so it keeps only check, move and "More".
    struct BulkActionsBar: View {
        let ids: Set<UUID>
        var isChecklist = false
        @Environment(AppServices.self) private var services
        @Environment(AppState.self) private var appState
        @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]

        var body: some View {
            Group {
                // `toggleCompletion` reopens only when every selected task is done, so the label says which.
                Button(completionTitle, systemImage: reopens ? "arrow.uturn.backward.circle" : "checkmark.circle") {
                    services.toggleCompletion(ids)
                }
                if !isChecklist { scheduleAndPriority }
                Spacer()
                Menu("Move to", systemImage: "folder") {
                    Button("Inbox", systemImage: "tray") { services.move(ids, toListWithID: nil) }
                    ForEach(lists.filter { !$0.isArchived }) { list in
                        Button(NameIcon.split(list.name).title) { services.move(ids, toListWithID: list.id) }
                    }
                }
                Spacer()
                Menu("More", systemImage: "ellipsis.circle") { TaskActionsMenu(ids: ids) }
                    .accessibilityLabel("More Actions")
            }
            .disabled(ids.isEmpty)
        }

        private var reopens: Bool {
            let tasks = services.tasks(withIDs: ids)
            return !tasks.isEmpty && tasks.allSatisfy(\.isCompleted)
        }

        private var completionTitle: String {
            switch (isChecklist, reopens) {
            case (true, true): "Uncheck"
            case (true, false): "Check"
            case (false, true): "Reopen"
            case (false, false): "Complete"
            }
        }

        @ViewBuilder
        private var scheduleAndPriority: some View {
            Group {
                Spacer()
                Menu("Schedule", systemImage: "calendar") {
                    ForEach(QuickSchedule.menuChoices) { choice in
                        Button(choice.title, systemImage: choice.symbolName) { services.schedule(ids, choice) }
                    }
                    Button("Schedule…", systemImage: "calendar") {
                        appState.scheduleRequest = ScheduleRequest(taskIDs: ids)
                    }
                }
                Spacer()
                Menu("Priority", systemImage: "flag") {
                    ForEach(Priority.allCases.reversed(), id: \.self) { priority in
                        Button(priority.label, systemImage: priority.symbolName) { services.setPriority(ids, priority) }
                    }
                }
            }
        }
    }
#endif
