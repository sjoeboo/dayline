import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// The content column: the tasks behind the sidebar selection, searchable and sortable.
struct TaskListView: View {
    let selection: SidebarSelection
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var appState = appState
        TaskListContent(selection: selection, today: appState.today, search: appState.searchText, sort: appState.sort)
            .navigationTitle(title)
            .searchable(text: $appState.searchText, isPresented: $appState.isSearchPresented, prompt: "Search")
            .toolbar {
                ToolbarItem(placement: .secondaryAction) {
                    Menu("View Options", systemImage: "line.3.horizontal.decrease.circle") {
                        Picker("Sort By", selection: $appState.sort) {
                            ForEach(TaskSort.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                #if os(iOS)
                    ToolbarItem(placement: .bottomBar) {
                        Spacer()
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("New Task", systemImage: "plus.circle.fill") { services.newTask() }
                            .labelStyle(.titleAndIcon)
                    }
                #else
                    ToolbarItem(placement: .primaryAction) {
                        Button("New Task", systemImage: "plus") { services.newTask() }
                            .help("New Task (⌘N)")
                    }
                #endif
            }
    }

    private var title: String {
        switch selection {
        case .smart(let smart): smart.title
        case .list(let id): services.list(withID: id).map { NameIcon.split($0.name).title } ?? "List"
        case .tag(let id): services.tag(withID: id).map { "@\($0.name)" } ?? "Tag"
        }
    }
}

/// Owns the `@Query`; re-created when the selection, day, search or sort changes.
private struct TaskListContent: View {
    let selection: SidebarSelection
    let today: LocalDay
    let search: String
    let sort: TaskSort
    @Query private var tasks: [TodoTask]
    @Environment(AppState.self) private var appState

    init(selection: SidebarSelection, today: LocalDay, search: String, sort: TaskSort) {
        self.selection = selection
        self.today = today
        self.search = search
        self.sort = sort
        _tasks = Query(TaskQueries.descriptor(for: selection, today: today))
    }

    var body: some View {
        @Bindable var appState = appState
        let visible = TaskSearch.filter(tasks, query: search)
        if visible.isEmpty {
            emptyState
        } else {
            List(selection: $appState.selectedTaskID) {
                switch selection {
                case .smart(.today):
                    let split = TaskGrouping.splitToday(visible, today: today)
                    section("Overdue", sort.sorted(split.overdue))
                    section("Today", sort.sorted(split.today))
                case .smart(.upcoming):
                    ForEach(TaskGrouping.byDay(visible)) { group in
                        section(
                            DueText.day(group.day, today: today, calendar: appState.calendar), sort.sorted(group.tasks))
                    }
                case .smart(.completed):
                    rows(visible)
                default:
                    rows(sort.sorted(visible))
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ tasks: [TodoTask]) -> some View {
        if !tasks.isEmpty {
            Section(title) { rows(tasks) }
        }
    }

    private func rows(_ tasks: [TodoTask]) -> some View {
        ForEach(tasks) { task in
            TaskRowView(task: task, today: today).tag(task.id)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            switch selection {
            case .smart(.inbox):
                ContentUnavailableView(
                    "Inbox Is Empty", systemImage: "tray",
                    description: Text("New tasks without a list land here."))
            case .smart(.today):
                ContentUnavailableView(
                    "Nothing Due Today", systemImage: "sun.max", description: Text("Enjoy the calm."))
            case .smart(.upcoming):
                ContentUnavailableView(
                    "Nothing Upcoming", systemImage: "calendar",
                    description: Text("Tasks due in the next two weeks appear here."))
            case .smart(.all):
                ContentUnavailableView(
                    "No Tasks", systemImage: "checklist", description: Text("Press ⌘N or + to add one."))
            case .smart(.completed):
                ContentUnavailableView(
                    "No Completed Tasks", systemImage: "checkmark.circle",
                    description: Text("Completed tasks are kept here."))
            case .list:
                ContentUnavailableView(
                    "No Tasks in This List", systemImage: "list.bullet", description: Text("Add one with ⌘N or +."))
            case .tag:
                ContentUnavailableView(
                    "No Tasks with This Tag", systemImage: "tag",
                    description: Text("Tag a task to see it here."))
            }
        }
    }
}

#Preview {
    PreviewHost {
        NavigationStack { TaskListView(selection: .smart(.today)) }
    }
}
