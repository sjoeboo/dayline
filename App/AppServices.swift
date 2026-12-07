import DaylineCore
import DaylineModels
import DaylineRecurrence
import Foundation
import Observation
import SwiftData
import os

/// The write layer for views: repositories wired to the main context, plus actions that combine UI state and
/// storage. Views call these; they never mutate models directly.
@MainActor
@Observable
final class AppServices {
    @ObservationIgnored let tasks: TaskRepository
    @ObservationIgnored let organization: OrganizationRepository
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let appState: AppState
    @ObservationIgnored private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Actions")

    @ObservationIgnored let settings: () -> DaylineSettings

    init(context: ModelContext, appState: AppState, settings: SettingsStore) {
        self.context = context
        self.appState = appState
        self.settings = { settings.settings }
        tasks = TaskRepository(
            context: context, now: AppClock.now, recurrence: SettingsAwareRecurrenceAdvancer(settings: settings),
            settings: { settings.settings })
        organization = OrganizationRepository(context: context, now: AppClock.now)
    }

    /// Runs a write and logs failures; a failed save shouldn't crash the UI.
    func perform(_ action: String, _ body: () throws -> Void) {
        do { try body() } catch {
            logger.error("\(action, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Creating

    /// Quick add (PROJECT.md §5.4): creates the planned task and registers an undo with `undoManager` (the window's,
    /// so ⌘Z and the receipt's Undo both work).
    @discardableResult
    func quickAdd(_ plan: QuickAddPlan, undoManager: UndoManager?) -> (task: TodoTask, createdListID: UUID?)? {
        guard plan.canAdd else { return nil }
        var result: (task: TodoTask, createdList: TaskList?)?
        perform("Quick add") { result = try plan.add(tasks: tasks, organization: organization) }
        guard let result else { return nil }
        let taskID = result.task.id
        let listID = result.createdList?.id
        if let undoManager {
            undoManager.registerUndo(withTarget: self) { services in
                MainActor.assumeIsolated { services.undoQuickAdd(taskID: taskID, createdListID: listID) }
            }
            undoManager.setActionName(String(localized: "Add Task"))
        }
        return (result.task, listID)
    }

    /// Deletes a quick-added task, and the list made for it if it's still empty.
    func undoQuickAdd(taskID: UUID, createdListID: UUID?) {
        // Directly: this is itself an undo, so it mustn't offer a "Deleted" toast of its own.
        let added = tasks(withIDs: [taskID])
        appState.selectedTaskIDs.remove(taskID)
        perform("Undo add") { try tasks.delete(added) }
        guard let listID = createdListID, let list = list(withID: listID), (list.tasks ?? []).isEmpty else { return }
        perform("Undo new list") { try organization.delete(list) }
    }

    // MARK: - Acting on selections

    func tasks(withIDs ids: Set<UUID>) -> [TodoTask] {
        guard !ids.isEmpty else { return [] }
        let wanted = Array(ids)
        let found = (try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { wanted.contains($0.id) })))
        return (found ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    func toggleCompletion(_ ids: Set<UUID>) {
        let targets = tasks(withIDs: ids)
        // Several: complete them all unless all are already complete, then reopen.
        let reopen = targets.allSatisfy(\.isCompleted)
        if reopen {
            perform("Reopen") { for task in targets { try tasks.uncomplete(task) } }
            return
        }
        perform("Complete") {
            let undo = try tasks.completeUndoably(targets)
            if !undo.isEmpty { appState.completionToast = CompletionToast(undo: undo) }
        }
    }

    /// The toast's Undo: puts completed tasks back as they were (repeating ones on their previous occurrence), or
    /// brings deleted ones back.
    func undoToast(_ toast: CompletionToast) {
        if appState.completionToast?.id == toast.id { appState.completionToast = nil }
        // Once per toast: the toast and ⌘Z can both reach this, and a second run would delete a newer completion
        // record of the same task, or restore deleted tasks twice.
        guard undoneCompletions.insert(toast.id).inserted else { return }
        if toast.isDeletion {
            var restored: [TodoTask] = []
            perform("Undo delete") { restored = try tasks.restore(toast.deleted) }
            if !restored.isEmpty { appState.selectedTaskIDs = Set(restored.map(\.id)) }
        } else {
            perform("Undo completion") { try tasks.undoCompletion(toast.undo) }
        }
    }

    /// Toasts whose completion was already undone (see `undoCompletion`).
    @ObservationIgnored private var undoneCompletions: Set<UUID> = []

    func schedule(_ ids: Set<UUID>, _ choice: QuickSchedule) {
        let day = choice.day(today: appState.today, firstWeekday: appState.calendar.firstWeekday)
        perform("Schedule") { try tasks.schedule(tasks(withIDs: ids), on: day) }
    }

    /// The schedule the picker starts from: the first task's (in list order).
    func scheduleDraft(for ids: Set<UUID>) -> ScheduleDraft {
        tasks(withIDs: ids).first.map(ScheduleDraft.init(task:)) ?? ScheduleDraft()
    }

    /// Commits the picker: every task takes the parts changed since `original`.
    func applySchedule(_ draft: ScheduleDraft, editedFrom original: ScheduleDraft, to ids: Set<UUID>) {
        perform("Apply schedule") {
            try tasks.applySchedule(draft, editedFrom: original, to: tasks(withIDs: ids))
        }
    }

    func setPriority(_ ids: Set<UUID>, _ priority: Priority) {
        perform("Set priority") { try tasks.setPriority(tasks(withIDs: ids), to: priority) }
    }

    func move(_ ids: Set<UUID>, toListWithID listID: UUID?) {
        perform("Move") { try tasks.move(tasks(withIDs: ids), to: listID.flatMap(list(withID:))) }
    }

    func toggleTag(_ tag: Tag, on ids: Set<UUID>) {
        perform("Toggle tag") { try tasks.toggleTag(tag, on: tasks(withIDs: ids)) }
    }

    func duplicate(_ ids: Set<UUID>) {
        var copies: Set<UUID> = []
        perform("Duplicate") {
            for task in tasks(withIDs: ids) { copies.insert(try tasks.duplicate(task).id) }
        }
        if !copies.isEmpty { appState.selectedTaskIDs = copies }
    }

    /// Deletes and offers Undo (the toast and ⌘Z), which brings the tasks back.
    func delete(_ ids: Set<UUID>) {
        let targets = tasks(withIDs: ids)
        guard !targets.isEmpty else { return }
        appState.selectedTaskIDs.subtract(ids)
        perform("Delete") {
            let deleted = try tasks.deleteForUndo(targets)
            appState.completionToast = CompletionToast(deleted: deleted)
        }
    }

    func deleteSelection() { delete(appState.selectedTaskIDs) }

    // MARK: - Checklists (D42)

    /// Unchecks every checked item in a checklist, ready to use again.
    func uncheckAll(inListWithID id: UUID) {
        guard let list = list(withID: id) else { return }
        perform("Uncheck all") { try tasks.uncheckAll(in: list) }
    }

    /// Deletes a list's checked items.
    func clearChecked(inListWithID id: UUID) {
        guard let list = list(withID: id) else { return }
        delete(Set((list.tasks ?? []).filter(\.isCompleted).map(\.id)))
    }

    /// Drag-to-reorder within a manually sorted list. `destination` uses SwiftUI's `onMove` convention.
    func move(_ source: IndexSet, to destination: Int, in visible: [TodoTask]) {
        guard let from = source.first, source.count == 1, visible.indices.contains(from) else { return }
        let task = visible[from]
        let index = from < destination ? destination - 1 : destination
        perform("Reorder") { try tasks.reorder(task, to: index, in: visible) }
    }

    /// Agenda drag, resize and drop (§5.7). A nil minute makes the task all-day.
    func place(_ task: TodoTask, on day: LocalDay, minute: Int?, durationMinutes: Int?) {
        perform("Place task") {
            try tasks.place(
                task, on: day, at: minute.flatMap { TimeOfDay(minutes: $0) }, durationMinutes: durationMinutes)
        }
    }

    // MARK: - Calendar events (D12)

    func dismiss(_ event: AgendaEvent) {
        perform("Dismiss event") { try DismissService(context: context, now: AppClock.now).dismiss(event.id) }
    }

    func undismiss(_ event: AgendaEvent) {
        perform("Restore event") { try DismissService(context: context, now: AppClock.now).undismiss(event.id) }
    }

    // MARK: - Rollover (§5.6, D11)

    /// Presents the rollover sheet if this device hasn't checked today and tasks are overdue. Called when the app
    /// becomes active, when the logical day changes, and after sync imports.
    func checkRollover() {
        let rollover = RolloverService(context: context, now: appState.now)
        if let shown = appState.rolloverTaskIDs {
            // Already open: drop tasks another device dealt with; close if none are left.
            let still = Set(((try? rollover.overdue(today: appState.today)) ?? []).map(\.id))
            let remaining = shown.filter(still.contains)
            appState.rolloverTaskIDs = remaining.isEmpty ? nil : remaining
            return
        }
        let lastCheck = (UserDefaults.standard.string(forKey: SettingsKey.lastRolloverCheckDay)).flatMap(LocalDay.init)
        let pending =
            (try? rollover.pendingRollover(
                now: appState.now(), calendar: appState.calendar, settings: settings(), lastCheckDay: lastCheck)) ?? []
        logger.notice(
            "Rollover check: last=\(lastCheck?.string ?? "-", privacy: .public) today=\(self.appState.today.string, privacy: .public) pending=\(pending.count)"
        )
        if !pending.isEmpty { appState.rolloverTaskIDs = pending.map(\.id) }
    }

    /// "Reschedule": applies the choices and records today's check.
    func applyRollover(_ decisions: [UUID: RolloverAction]) {
        perform("Rollover") {
            try RolloverService(context: context, now: appState.now).apply(decisions, today: appState.today)
        }
        finishRollover()
    }

    /// "Not now" (or after applying): don't ask again until the next logical day.
    func finishRollover() {
        UserDefaults.standard.set(appState.today.string, forKey: SettingsKey.lastRolloverCheckDay)
        appState.rolloverTaskIDs = nil
    }

    /// Settings → Reset Local Data (sync must be off, or it would delete everywhere).
    func resetLocalData() {
        appState.selectedTaskIDs = []
        appState.selection = .smart(.inbox)
        perform("Reset local data") {
            for model in [
                TodoTask.self, Subtask.self, TaskList.self, Folder.self, Tag.self, DismissedEvent.self, Completion.self,
            ] as [any PersistentModel.Type]
                as [any PersistentModel.Type]
            {
                try context.delete(model: model)
            }
            try context.save()
        }
    }

    /// Merges duplicate folders, lists, tags and dismissed events (D28).
    func dedupe() {
        perform("Dedupe") {
            let report = try DedupeService(context: context, now: AppClock.now).run()
            if report.total > 0 { logger.info("Merged \(report.total, privacy: .public) duplicates") }
        }
    }

    // MARK: - Lookup and navigation

    func open(_ link: DeepLink) {
        switch link {
        case .today:
            appState.selection = .smart(.today)
            appState.selectedTaskID = nil
        case .timeline:
            appState.agendaMode = .timeline
            appState.selection = .agenda
            appState.selectedTaskID = nil
        case .list(let id):
            guard list(withID: id) != nil else { return }
            appState.selection = .list(id)
            appState.selectedTaskID = nil
        case .task(let id):
            guard let task = task(withID: id) else { return }
            appState.selection = task.list.map { .list($0.id) } ?? .smart(task.isCompleted ? .completed : .inbox)
            appState.selectedTaskID = id
        case .newTask:
            // Adds to the Inbox with the default priority, like the sidebar's "+".
            appState.presentQuickAdd(placement: NewTaskPlacement(priority: settings().defaultPriority))
        }
    }

    func list(withID id: UUID) -> TaskList? {
        try? context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == id })).first
    }

    func tag(withID id: UUID) -> Tag? {
        try? context.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first
    }

    func task(withID id: UUID) -> TodoTask? {
        try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first
    }

    #if DEBUG
        func seedSampleData() {
            perform("Seed") { try PreviewData.seed(context, now: Date(), calendar: .autoupdatingCurrent) }
        }

        /// 10k tasks in 300 lists, for performance work (prompt 18). Erase All Data removes them.
        func seedStressData() {
            perform("Seed stress data") { try StressData.seed(context, today: appState.today, now: appState.now()) }
        }

        /// Moves the app clock a day forward and checks for rollover, as if the day just ended.
        func debugAdvanceLogicalDay() {
            AppClock.offset += 24 * 60 * 60
            appState.refreshToday()
            checkRollover()
        }

        func eraseAllData() {
            appState.selectedTaskIDs = []
            perform("Erase") {
                for model in [TodoTask.self, Subtask.self, TaskList.self, Folder.self, Tag.self, Completion.self]
                    as [any PersistentModel.Type]
                    as [any PersistentModel.Type]
                {
                    try context.delete(model: model)
                }
                try context.save()
            }
        }
    #endif
}
