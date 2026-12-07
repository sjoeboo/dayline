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
    @Environment(SettingsStore.self) private var settings
    @Query(sort: \Tag.sortOrder) private var tags: [Tag]
    #if os(iOS)
        @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        @Bindable var appState = appState
        TaskListContent(
            selection: selection, today: appState.today, search: appState.searchText,
            sort: settings.settings.viewSorts.sort(for: selection),
            showCompleted: settings.settings.showCompleted || isChecklist,
            tagFilter: canFilterByTag ? appState.tagFilter : nil, isChecklist: isChecklist
        )
        .navigationTitle(title)
        .searchable(
            text: $appState.searchText, isPresented: $appState.isSearchPresented,
            prompt: "Search, or #list @tag due:today is:done"
        )
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Menu("View Options", systemImage: "line.3.horizontal.decrease.circle") {
                    Section { editOrganizationButton }
                    Picker("Sort By", selection: sort) {
                        ForEach(TaskSort.allCases) { Text($0.title).tag($0) }
                    }
                    // A checklist always shows what's checked (D42).
                    if !isChecklist { Toggle("Show Completed", isOn: showCompleted) }
                    if canFilterByTag, !tags.isEmpty {
                        Picker("Filter by Tag", selection: $appState.tagFilter) {
                            Text("All Tags").tag(UUID?.none)
                            ForEach(tags) { Text("@\($0.name)").tag(Optional($0.id)) }
                        }
                    }
                }
                .symbolVariant(appState.tagFilter != nil && canFilterByTag ? .fill : .none)
            }
            #if os(iOS)
                ToolbarItem(placement: .topBarTrailing) {
                    // Not `EditButton`: it would toggle the navigation stack's edit mode, not this view's.
                    Button(editMode.isEditing ? "Done" : "Edit") { setEditing(!editMode.isEditing) }
                        .fontWeight(editMode.isEditing ? .semibold : .regular)
                        .accessibilityIdentifier("taskListEdit")
                }
                if editMode.isEditing {
                    ToolbarItemGroup(placement: .bottomBar) {
                        BulkActionsBar(ids: appState.selectedTaskIDs, isChecklist: isChecklist)
                    }
                } else {
                    ToolbarItem(placement: .bottomBar) { Spacer() }
                    ToolbarItem(placement: .bottomBar) {
                        Button("New Task", systemImage: "plus.circle.fill") { presentQuickAdd() }
                    }
                }
            #else
                ToolbarItem(placement: .primaryAction) {
                    Button("New Task", systemImage: "plus") { presentQuickAdd() }
                        .help("New Task (⌘N)")
                }
            #endif
        }
        #if os(iOS)
            // Outside `.toolbar`, so the Edit button and the bulk-actions bar see the same edit mode as the list.
            .environment(\.editMode, $editMode)
            // Leave edit mode on another list. Not otherwise: clearing the selection here would drop a task that
            // a notification or link just revealed (RootView clears it on a plain list change).
            .onChange(of: selection) { if editMode.isEditing { setEditing(false) } }
        #endif
    }

    #if os(iOS)
        /// Selection starts empty each way: entering edit mode shouldn't carry the pushed task, and leaving it
        /// shouldn't leave a hidden multi-selection behind.
        private func setEditing(_ editing: Bool) {
            appState.selectedTaskIDs = []
            withAnimation { editMode = editing ? .active : .inactive }
        }
    #endif

    /// "Edit List…" / "Edit Tag…": the same editor as the sidebar's context menu, from the screen itself.
    @ViewBuilder
    private var editOrganizationButton: some View {
        switch selection {
        case .list(let id):
            Button("Edit List…", systemImage: "pencil") { appState.organizationEditor = .list(id) }
        case .tag(let id):
            Button("Edit Tag…", systemImage: "pencil") { appState.organizationEditor = .tag(id) }
        default:
            EmptyView()
        }
    }

    /// Into this view's list, tag or day: its own `selection`, not whatever `appState.selection` says (D46).
    private func presentQuickAdd() {
        appState.presentQuickAdd(placement: .for(selection, today: appState.today, settings: settings.settings))
    }

    private var isChecklist: Bool {
        if case .list(let id) = selection { return services.list(withID: id)?.isChecklist == true }
        return false
    }

    /// A tag view is already filtered by its tag.
    private var canFilterByTag: Bool {
        if case .tag = selection { return false }
        return true
    }

    /// This view's sort, remembered per view and synced (D43).
    private var sort: Binding<TaskSort> {
        Binding(
            get: { settings.settings.viewSorts.sort(for: selection) },
            set: { settings.settings.viewSorts.set($0, for: selection) })
    }

    private var showCompleted: Binding<Bool> {
        Binding(get: { settings.settings.showCompleted }, set: { settings.settings.showCompleted = $0 })
    }

    private var title: String {
        switch selection {
        case .smart(let smart): smart.title
        case .list(let id): services.list(withID: id).map { NameIcon.split($0.name).title } ?? "List"
        case .tag(let id): services.tag(withID: id).map { "@\($0.name)" } ?? "Tag"
        case .agenda: "Agenda"
        }
    }
}

/// Owns the `@Query`; re-created when the selection, day, search, sort or completed-visibility changes.
private struct TaskListContent: View {
    let selection: SidebarSelection
    let today: LocalDay
    let search: String
    let sort: TaskSort
    let showCompleted: Bool
    let tagFilter: UUID?
    let isChecklist: Bool
    @Query private var tasks: [TodoTask]
    @State private var isConfirmingClear = false
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @State private var scheduleTarget: UUID?
    @Environment(SettingsStore.self) private var settings
    #if os(iOS)
        @Environment(\.editMode) private var editMode
    #endif

    init(
        selection: SidebarSelection, today: LocalDay, search: String, sort: TaskSort, showCompleted: Bool,
        tagFilter: UUID?, isChecklist: Bool
    ) {
        self.tagFilter = tagFilter
        self.isChecklist = isChecklist
        self.selection = selection
        self.today = today
        self.search = search
        self.sort = sort
        self.showCompleted = showCompleted
        // Search covers every task, not just this list (D37); "is:done" brings completed ones in too.
        let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty
        let includeCompleted = showCompleted || SearchQuery(search).wantsCompleted
        _tasks = Query(
            TaskQueries.descriptor(
                for: searching ? .smart(.all) : selection, today: today, includeCompleted: includeCompleted))
    }

    private var contextListID: UUID? {
        if case .list(let id) = selection { return id }
        return nil
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Search and the tag filter, applied to the query's results.
    private var filtered: [TodoTask] {
        TaskSearch.filter(TaskSearch.filter(tasks, query: search, today: today), tagID: tagFilter)
    }

    /// Drag-to-reorder only where manual order is what you see.
    private var canReorder: Bool {
        guard sort == .manual, !isSearching, tagFilter == nil else { return false }
        switch selection {
        case .smart(.inbox), .list, .tag: return true
        default: return false
        }
    }

    var body: some View {
        let visible = filtered
        let parts = TaskGrouping.partitionCompleted(visible)
        selectableList {
            listRows(visible: visible, parts: parts)
        }
        .taskCardCanvas()
        .completionToast()
        #if os(iOS)
            // Completing, moving or deleting takes tasks out of view; they shouldn't stay selected out of sight.
            .onChange(of: visible.map(\.id)) { _, ids in
                guard editMode?.wrappedValue.isEditing == true else { return }
                appState.selectedTaskIDs.formIntersection(ids)
            }
        #endif
        .overlay {
            // Completed shows its stats even before anything's in the list.
            if visible.isEmpty, selection != .smart(.completed) || isSearching {
                // Only an empty state with buttons takes touches; the rest let taps reach the list (its New Task
                // row) underneath.
                emptyState.allowsHitTesting(emptyStateHasActions)
            }
        }
        #if os(macOS)
            .contextMenu(forSelectionType: UUID.self) { ids in
                TaskActionsMenu(ids: ids)
            } primaryAction: { ids in
                // Double-click / Return: open the task and edit its title.
                appState.selectedTaskIDs = ids
                if ids.count == 1 { appState.titleFocusRequest = ids.first }
            }
        #else
            // No primary action on iOS: it would swallow the tap that selects (and pushes) the row.
            .contextMenu(forSelectionType: UUID.self) { ids in
                TaskActionsMenu(ids: ids)
            }
        #endif
        #if os(macOS)
            .onKeyPress(.space) {
                guard !appState.selectedTaskIDs.isEmpty else { return .ignored }
                services.toggleCompletion(appState.selectedTaskIDs)
                return .handled
            }
            .onKeyPress(keys: [.delete], phases: .down) { press in
                guard press.modifiers.contains(.command), !appState.selectedTaskIDs.isEmpty else { return .ignored }
                services.deleteSelection()
                return .handled
            }
            .onDeleteCommand { services.deleteSelection() }
        #endif
        // On the list, not the section header: presentations attached inside a section are unreliable.
        .confirmationDialog(
            "Delete the checked items?", isPresented: $isConfirmingClear, titleVisibility: .visible
        ) {
            Button("Delete Checked Items", role: .destructive) {
                if let listID = contextListID { withAnimation { services.clearChecked(inListWithID: listID) } }
            }
        }
        .confirmationDialog(
            "Schedule", isPresented: Binding(get: { scheduleTarget != nil }, set: { if !$0 { scheduleTarget = nil } })
        ) {
            ForEach(QuickSchedule.menuChoices) { choice in
                Button(choice.title) {
                    if let id = scheduleTarget { services.schedule([id], choice) }
                }
            }
            Button("Schedule…") {
                if let id = scheduleTarget { appState.scheduleRequest = ScheduleRequest(taskIDs: [id]) }
            }
        }
        #if os(macOS)
            // Anchored on the first requested row; on the list itself if none of them is showing.
            .schedulePicker(request: unanchoredRequest(visible: visible), arrowEdge: .trailing)
        #else
            .schedulePicker(request: scheduleRequest)
        #endif
    }

    private var scheduleRequest: Binding<ScheduleRequest?> {
        Binding(get: { appState.scheduleRequest }, set: { appState.scheduleRequest = $0 })
    }

    /// The first visible row among the requested tasks, which the macOS popover points at.
    private func anchorID(visible: [TodoTask]) -> UUID? {
        guard let ids = appState.scheduleRequest?.taskIDs else { return nil }
        return sort.sorted(visible).first { ids.contains($0.id) }?.id
    }

    private func unanchoredRequest(visible: [TodoTask]) -> Binding<ScheduleRequest?> {
        let anchored = anchorID(visible: visible) != nil
        return Binding(
            get: { anchored ? nil : appState.scheduleRequest },
            set: { if !anchored { appState.scheduleRequest = $0 } })
    }

    private func rowRequest(for id: UUID) -> Binding<ScheduleRequest?> {
        Binding(
            get: {
                guard let request = appState.scheduleRequest,
                    anchorID(visible: filtered) == id
                else { return nil }
                return request
            },
            set: { appState.scheduleRequest = $0 })
    }

    /// Mac, iPad and iPhone edit mode: multi-select. iPhone otherwise: single selection, which the split view turns
    /// into a push (a `Set` selection only selects in edit mode there).
    @ViewBuilder
    private func selectableList<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        @Bindable var appState = appState
        #if os(iOS)
            if editMode?.wrappedValue.isEditing == true {
                List(selection: $appState.selectedTaskIDs, content: content)
            } else {
                List(selection: $appState.selectedTaskID, content: content)
            }
        #else
            List(selection: $appState.selectedTaskIDs, content: content)
        #endif
    }

    @ViewBuilder
    private func listRows(visible: [TodoTask], parts: (open: [TodoTask], completed: [TodoTask])) -> some View {
        switch isSearching ? .smart(.all) : selection {
        case .smart(.today):
            let split = TaskGrouping.splitToday(parts.open, today: today)
            if !isSearching, tagFilter == nil, !parts.open.isEmpty {
                Section {
                    TodayHeader(open: split.overdue + split.today)
                        .taskCard()
                        .selectionDisabled()
                }
            }
            overdueSection(sort.sorted(split.overdue))
            section("Today", sort.sorted(split.today), day: today)
        case .smart(.upcoming):
            ForEach(TaskGrouping.byDay(parts.open)) { group in
                section(
                    DueText.day(group.day, today: today, calendar: appState.calendar), sort.sorted(group.tasks),
                    day: group.day)
            }
        case .smart(.completed):
            if !isSearching, tagFilter == nil {
                Section { CompletionStatsView().taskCard().selectionDisabled() }
            }
            rows(visible)
        default:
            let open = sort.sorted(parts.open)
            if canReorder {
                rows(open).onMove { services.move($0, to: $1, in: open) }
            } else {
                rows(open)
            }
        }
        if selection != .smart(.completed), !isSearching {
            QuickAddField(placement: NewTaskPlacement.for(selection, today: today, settings: settings.settings))
                // Lines the ⊕ up with the rows' checkboxes, which leave room for the list-colour bar.
                .padding(.leading, settings.settings.showListColorInRows ? 12 : 0)
                .taskCard(compact: true)
                .selectionDisabled()
        }
        // While searching, results come from every task, so completed matches show here even in Completed (M3).
        if isChecklist, !isSearching {
            checkedSection(parts.completed)
        } else if selection != .smart(.completed) || isSearching {
            section("Completed", parts.completed)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ tasks: [TodoTask], day: LocalDay? = nil) -> some View {
        if !tasks.isEmpty {
            Section(title) { rows(tasks, day: day) }
        }
    }

    /// Overdue tasks with a header menu that reschedules all of them at once (Today, Tomorrow, Next Week, or the
    /// picker), instead of selecting each one.
    @ViewBuilder
    private func overdueSection(_ tasks: [TodoTask]) -> some View {
        if !tasks.isEmpty {
            let ids = Set(tasks.map(\.id))
            Section {
                rows(tasks)
            } header: {
                HStack {
                    Text("Overdue")
                    Spacer()
                    Menu {
                        ForEach(QuickSchedule.menuChoices.filter { $0 != .noDate }) { choice in
                            Button(choice.title, systemImage: choice.symbolName) {
                                withAnimation { services.schedule(ids, choice) }
                            }
                        }
                        Button("Pick a Date…", systemImage: "calendar") {
                            appState.scheduleRequest = ScheduleRequest(taskIDs: ids)
                        }
                    } label: {
                        Label("Reschedule", systemImage: "calendar.badge.clock")
                            .labelStyle(.titleAndIcon)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .accessibilityHint("Moves all \(tasks.count) overdue tasks")
                }
                .textCase(nil)
            }
        }
    }

    /// A checklist's checked items stay put until unchecked (to buy again) or cleared.
    @ViewBuilder
    private func checkedSection(_ checked: [TodoTask]) -> some View {
        if !checked.isEmpty, let listID = contextListID {
            Section {
                rows(checked)
            } header: {
                HStack {
                    Text("Checked (\(checked.count))")
                    Spacer()
                    Button("Uncheck All") {
                        withAnimation { services.uncheckAll(inListWithID: listID) }
                    }
                    Button("Clear", role: .destructive) { isConfirmingClear = true }
                }
                .buttonStyle(.borderless)
                .textCase(nil)
            }
        }
    }

    /// - Parameter day: The day the section header names, if any (see `TaskRowView.contextDay`).
    private func rows(_ tasks: [TodoTask], day: LocalDay? = nil) -> some DynamicViewContent {
        ForEach(tasks) { task in
            TaskRowView(
                task: task, today: today, contextListID: contextListID, contextDay: day,
                sizesByDuration: selection == .smart(.today) && !isSearching
            )
            .tag(task.id)
            .taskCard(isSelected: isSelected(task.id), compact: settings.settings.compactRows)
            #if os(macOS)
                .schedulePicker(request: rowRequest(for: task.id), arrowEdge: .trailing)
            #endif
            #if os(iOS)
                .swipeActions(edge: .leading) {
                    Button(task.isCompleted ? "Reopen" : "Complete", systemImage: "checkmark") {
                        services.toggleCompletion([task.id])
                    }
                    .tint(Color.success)
                }
                // A full swipe defers to tomorrow, the most common reschedule. Delete stays a deliberate tap,
                // so a long swipe can't lose a task.
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Tomorrow", systemImage: "sunrise") {
                        withAnimation { services.schedule([task.id], .tomorrow) }
                    }
                    .tint(Color.warning)
                    Button("Schedule", systemImage: "calendar") { scheduleTarget = task.id }
                    .tint(.indigo)
                    Button("Delete", systemImage: "trash", role: .destructive) { services.delete([task.id]) }
                }
            #endif
        }
    }

    private func isSelected(_ id: UUID) -> Bool {
        appState.selectedTaskIDs.contains(id) || appState.selectedTaskID == id
    }

    private var emptyStateHasActions: Bool {
        !isSearching && tagFilter == nil && selection == .smart(.today)
    }

    @ViewBuilder
    private var emptyState: some View {
        if isSearching {
            ContentUnavailableView.search(text: search)
        } else if tagFilter != nil {
            ContentUnavailableView(
                "No Tasks with This Tag", systemImage: "tag", description: Text("Change the filter in View Options."))
        } else {
            switch selection {
            case .smart(.inbox):
                ContentUnavailableView(
                    "Inbox Is Empty", systemImage: "tray", description: Text("New tasks without a list land here."))
            case .smart(.today):
                // The usual next step from an empty Today is to pull something in.
                TodayEmptyState()
            case .smart(.upcoming):
                ContentUnavailableView(
                    "Nothing Upcoming", systemImage: "calendar",
                    description: Text("Tasks due in the next two weeks appear here."))
            case .smart(.all):
                ContentUnavailableView("No Tasks", systemImage: "checklist", description: Text("Add one below."))
            case .smart(.completed):
                ContentUnavailableView(
                    "No Completed Tasks", systemImage: "checkmark.circle",
                    description: Text("Completed tasks are kept here."))
            case .list:
                ContentUnavailableView(
                    "No Tasks in This List", systemImage: "list.bullet", description: Text("Add one below."))
            case .tag:
                ContentUnavailableView(
                    "No Tasks with This Tag", systemImage: "tag", description: Text("Tag a task to see it here."))
            case .agenda:
                EmptyView()
            }
        }
    }
}

#Preview {
    PreviewHost {
        NavigationStack { TaskListView(selection: .smart(.today)) }
    }
}
