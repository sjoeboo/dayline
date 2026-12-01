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
    @ObservationIgnored private let appState: AppState
    @ObservationIgnored private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Actions")

    init(context: ModelContext, appState: AppState, settings: SettingsStore) {
        self.context = context
        self.appState = appState
        tasks = TaskRepository(
            context: context, now: Date.init, recurrence: SettingsAwareRecurrenceAdvancer(settings: settings),
            settings: { settings.settings })
        organization = OrganizationRepository(context: context, now: Date.init)
    }

    /// Runs a write and logs failures; a failed save shouldn't crash the UI.
    func perform(_ action: String, _ body: () throws -> Void) {
        do { try body() } catch { logger.error("\(action) failed: \(error.localizedDescription)") }
    }

    // MARK: - Creating

    /// ⌘N / "+": an untitled task where the selection suggests, selected with its title focused.
    func newTask() {
        guard let task = createTask(title: String(localized: "New Task")) else { return }
        appState.selectedTaskID = task.id
        appState.titleFocusRequest = task.id
    }

    /// Creates a task placed by the current selection (inline "new task" row).
    @discardableResult
    func createTask(title: String) -> TodoTask? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let placement = NewTaskPlacement.for(appState.selection, today: appState.today)
        var created: TodoTask?
        perform("Create task") {
            created = try tasks.create(
                title: trimmed,
                list: placement.listID.flatMap(list(withID:)),
                dueDay: placement.dueDay,
                tags: placement.tagID.flatMap(tag(withID:)).map { [$0] } ?? [])
        }
        return created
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
        perform("Toggle completion") {
            for task in targets {
                if reopen { try tasks.uncomplete(task) } else if !task.isCompleted { try tasks.complete(task) }
            }
        }
    }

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

    func delete(_ ids: Set<UUID>) {
        let targets = tasks(withIDs: ids)
        appState.selectedTaskIDs.subtract(ids)
        perform("Delete") { try tasks.delete(targets) }
    }

    func deleteSelection() { delete(appState.selectedTaskIDs) }

    /// Drag-to-reorder within a manually sorted list. `destination` uses SwiftUI's `onMove` convention.
    func move(_ source: IndexSet, to destination: Int, in visible: [TodoTask]) {
        guard let from = source.first, source.count == 1, visible.indices.contains(from) else { return }
        let task = visible[from]
        let index = from < destination ? destination - 1 : destination
        perform("Reorder") { try tasks.reorder(task, to: index, in: visible) }
    }

    // MARK: - Lookup and navigation

    func open(_ link: DeepLink) {
        switch link {
        case .today:
            appState.selection = .smart(.today)
            appState.selectedTaskID = nil
        case .list(let id):
            guard list(withID: id) != nil else { return }
            appState.selection = .list(id)
            appState.selectedTaskID = nil
        case .task(let id):
            guard let task = task(withID: id) else { return }
            appState.selection = task.list.map { .list($0.id) } ?? .smart(task.isCompleted ? .completed : .inbox)
            appState.selectedTaskID = id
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

        func eraseAllData() {
            appState.selectedTaskIDs = []
            perform("Erase") {
                for model in [TodoTask.self, Subtask.self, TaskList.self, Folder.self, Tag.self]
                    as [any PersistentModel.Type]
                {
                    try context.delete(model: model)
                }
                try context.save()
            }
        }
    #endif
}
