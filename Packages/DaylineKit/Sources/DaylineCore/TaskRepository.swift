import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// The single write path for tasks and subtasks, so business rules live in one place (PROJECT.md §3).
///
/// Every write stamps `updatedAt` (subtask writes stamp the parent task) and saves the context.
@MainActor
public final class TaskRepository {
    public let context: ModelContext
    private let now: () -> Date
    private let recurrence: any RecurrenceAdvancing
    private let settings: () -> DaylineSettings

    /// - Parameters:
    ///   - now: The clock. The app passes `Date.init`; tests pass a fixed or stepping clock.
    ///   - recurrence: Handles completing repeating tasks, normally a `ScheduleRecurrenceAdvancer`.
    ///   - settings: Read on each write, so changes apply without rebuilding the repository.
    public init(
        context: ModelContext, now: @escaping () -> Date, recurrence: any RecurrenceAdvancing,
        settings: @escaping () -> DaylineSettings = { DaylineSettings() }
    ) {
        self.context = context
        self.now = now
        self.recurrence = recurrence
        self.settings = settings
    }

    // MARK: - Tasks

    /// Creates a task at the end of its list (or the Inbox when `list` is nil).
    @discardableResult
    public func create(
        title: String,
        list: TaskList? = nil,
        dueDay: LocalDay? = nil,
        dueTime: TimeOfDay? = nil,
        durationMinutes: Int? = nil,
        priority: Priority = .none,
        tags: [Tag] = [],
        notesMarkdown: String = "",
        recurrence: RecurrenceRule? = nil
    ) throws -> TodoTask {
        let task = TodoTask(title: title, list: list, sortOrder: try endSortOrder(in: list), now: now())
        context.insert(task)
        task.dueLocalDay = dueDay
        task.dueTime = dueDay == nil ? nil : dueTime
        task.durationMinutes = task.dueTime == nil ? nil : durationMinutes
        task.priorityLevel = priority
        task.tags = tags
        task.notesMarkdown = notesMarkdown
        task.recurrenceRule = recurrence
        try context.save()
        return task
    }

    /// Applies `change` and stamps `updatedAt`.
    public func update(_ task: TodoTask, _ change: (TodoTask) -> Void) throws {
        change(task)
        task.updatedAt = now()
        try context.save()
    }

    /// Typing (title, notes): applies the change and `updatedAt` now, but saves once typing pauses, so a long note
    /// isn't a CloudKit upload, widget reload and reminder check per keystroke (m3). Any other save writes it sooner.
    public func edit(_ task: TodoTask, _ change: (TodoTask) -> Void) {
        change(task)
        task.updatedAt = now()
        pendingSave?.cancel()
        // Weak: a pending save must not outlive the repository (and its store).
        pendingSave = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled, let self else { return }
            self.pendingSave = nil
            try? self.context.save()
        }
    }

    /// Saves now if an `edit` is waiting.
    public func flushEdits() throws {
        guard pendingSave != nil else { return }
        pendingSave?.cancel()
        pendingSave = nil
        try context.save()
    }

    private var pendingSave: Task<Void, Never>?
    /// How long `edit` waits for typing to pause.
    public var saveDelay: Duration = .milliseconds(600)

    /// Moves a task to another list (nil = Inbox), placing it last there.
    public func move(_ task: TodoTask, to list: TaskList?) throws {
        guard task.list?.persistentModelID != list?.persistentModelID else { return }
        let sortOrder = try endSortOrder(in: list)
        task.list = list
        task.sortOrder = sortOrder
        task.updatedAt = now()
        try context.save()
    }

    /// Moves `task` to `index` in `siblings` (the current display order). See `SortOrder.move`.
    public func reorder(_ task: TodoTask, to index: Int, in siblings: [TodoTask]) throws {
        let stamp = now()
        for changed in SortOrder.move(task, to: index, in: siblings) {
            changed.updatedAt = stamp
        }
        try context.save()
    }

    /// Completes a task. A repeating task is handed to the recurrence advancer, which may reschedule it instead.
    ///
    /// Completing a task never changes its subtasks (PROJECT.md §5.2).
    public func complete(_ task: TodoTask) throws {
        guard !task.isCompleted else { return }
        let stamp = now()
        // History (D36): every completion, each occurrence of a repeating task included. Checking off groceries
        // isn't progress worth charting, so checklists (D42) don't record any.
        if task.list?.isChecklist != true {
            context.insert(
                Completion(
                    taskID: task.id, title: task.title, listID: task.list?.id, completedAt: stamp,
                    wasRepeating: task.isRepeating))
        }
        if !(task.isRepeating && recurrence.advance(task, completedAt: stamp)) {
            task.isCompleted = true
            task.completedAt = stamp
        }
        task.updatedAt = stamp
        try context.save()
    }

    public func uncomplete(_ task: TodoTask) throws {
        guard task.isCompleted else { return }
        // Reopening takes back the completion it recorded (checklists record none).
        if task.list?.isChecklist != true {
            let id = task.id
            var latest = FetchDescriptor<Completion>(
                predicate: #Predicate { $0.taskID == id }, sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
            latest.fetchLimit = 1
            if let completion = try context.fetch(latest).first { context.delete(completion) }
        }
        task.isCompleted = false
        task.completedAt = nil
        task.updatedAt = now()
        try context.save()
    }

    /// Completes `tasks` and returns what the undo toast needs to put each one back exactly: for a repeating task,
    /// its previous due day, rule and checked subtasks, which `uncomplete` can't restore once the series advanced.
    /// Tasks that were already completed are skipped.
    public func completeUndoably(_ tasks: [TodoTask]) throws -> [CompletionUndo] {
        let snapshots = tasks.filter { !$0.isCompleted }.map(CompletionUndo.init(task:))
        for task in tasks { try complete(task) }
        return snapshots
    }

    /// Puts tasks back as they were before `completeUndoably`, taking back the completions it recorded (D36).
    public func undoCompletion(_ snapshots: [CompletionUndo]) throws {
        let stamp = now()
        for snapshot in snapshots {
            let id = snapshot.taskID
            guard let task = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first
            else { continue }
            if snapshot.recordedCompletion {
                var latest = FetchDescriptor<Completion>(
                    predicate: #Predicate { $0.taskID == id },
                    sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
                latest.fetchLimit = 1
                if let completion = try context.fetch(latest).first { context.delete(completion) }
            }
            task.isCompleted = false
            task.completedAt = nil
            task.dueDay = snapshot.dueDay
            task.recurrence = snapshot.recurrence
            for subtask in task.subtasks ?? [] {
                subtask.isCompleted = snapshot.completedSubtaskIDs.contains(subtask.id)
            }
            task.updatedAt = stamp
        }
        try context.save()
    }

    /// Unchecks every checked item in `list`, for reusing a checklist (next week's groceries). Returns the items it
    /// reopened, so the caller can offer undo.
    @discardableResult
    public func uncheckAll(in list: TaskList) throws -> [TodoTask] {
        let checked = (list.tasks ?? []).filter(\.isCompleted)
        guard !checked.isEmpty else { return [] }
        let stamp = now()
        for task in checked {
            task.isCompleted = false
            task.completedAt = nil
            task.updatedAt = stamp
        }
        try context.save()
        return checked
    }

    /// Deletes a task and (by cascade) its subtasks.
    public func delete(_ task: TodoTask) throws {
        context.delete(task)
        try context.save()
    }

    // MARK: - Subtasks

    @discardableResult
    public func addSubtask(_ title: String, to task: TodoTask) throws -> Subtask {
        let subtask = Subtask(title: title, sortOrder: SortOrder.after((task.subtasks ?? []).map(\.sortOrder)))
        context.insert(subtask)
        subtask.task = task
        task.updatedAt = now()
        try context.save()
        return subtask
    }

    public func updateSubtask(_ subtask: Subtask, _ change: (Subtask) -> Void) throws {
        change(subtask)
        subtask.task?.updatedAt = now()
        try context.save()
    }

    /// Checks or unchecks a subtask. With `autoCompleteParentWhenSubtasksDone` on, checking the last open subtask
    /// completes the parent (which advances it if it repeats). Off by default (PROJECT.md §5.2).
    public func setSubtask(_ subtask: Subtask, completed: Bool) throws {
        try updateSubtask(subtask) { $0.isCompleted = completed }
        if completed, settings().autoCompleteParentWhenSubtasksDone, let parent = subtask.task, !parent.isCompleted,
            (parent.subtasks ?? []).allSatisfy(\.isCompleted)
        {
            try complete(parent)
        }
    }

    public func reorderSubtask(_ subtask: Subtask, to index: Int, in siblings: [Subtask]) throws {
        SortOrder.move(subtask, to: index, in: siblings)
        subtask.task?.updatedAt = now()
        try context.save()
    }

    public func deleteSubtask(_ subtask: Subtask) throws {
        let parent = subtask.task
        context.delete(subtask)
        parent?.updatedAt = now()
        try context.save()
    }

    // MARK: - Helpers

    private func endSortOrder(in list: TaskList?) throws -> Double {
        if let list {
            return SortOrder.after((list.tasks ?? []).map(\.sortOrder))
        }
        var descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { $0.list == nil }, sortBy: [SortDescriptor(\.sortOrder, order: .reverse)])
        descriptor.fetchLimit = 1
        return SortOrder.after(try context.fetch(descriptor).map(\.sortOrder))
    }
}

// MARK: - Row and bulk actions

extension TaskRepository {
    /// Completes an open task or reopens a completed one.
    public func toggleCompletion(_ task: TodoTask) throws {
        if task.isCompleted { try uncomplete(task) } else { try complete(task) }
    }

    public func complete(_ tasks: [TodoTask]) throws {
        for task in tasks { try complete(task) }
    }

    public func delete(_ tasks: [TodoTask]) throws {
        for task in tasks { context.delete(task) }
        try context.save()
    }

    /// Deletes tasks and returns what `restore` needs to bring them back (⌘Z, the Undo bar).
    public func deleteForUndo(_ tasks: [TodoTask]) throws -> [DeletedTask] {
        let snapshots = tasks.map(DeletedTask.init)
        try delete(tasks)
        return snapshots
    }

    /// Recreates deleted tasks with new IDs, in their list (if it still exists) and with their tags and subtasks.
    /// New IDs because sync treats a delete as final: a task recreated under its old ID would be deleted again by
    /// the next server sync. Completions recorded for the old ID move to the new one, so stats and "reopen" still
    /// find them. Returns the new tasks.
    @discardableResult
    public func restore(_ deleted: [DeletedTask]) throws -> [TodoTask] {
        let stamp = now()
        let listIDs = deleted.compactMap(\.listID)
        let tagIDs = Array(Set(deleted.flatMap(\.tagIDs)))
        let oldIDs = deleted.map(\.id)
        let lists = Dictionary(
            try context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { listIDs.contains($0.id) })).map {
                ($0.id, $0)
            }, uniquingKeysWith: { first, _ in first })
        let tags = Dictionary(
            try context.fetch(FetchDescriptor<Tag>(predicate: #Predicate { tagIDs.contains($0.id) })).map {
                ($0.id, $0)
            },
            uniquingKeysWith: { first, _ in first })
        let completions = try context.fetch(
            FetchDescriptor<Completion>(predicate: #Predicate { $0.taskID.flatMap { oldIDs.contains($0) } ?? false }))
        var restored: [TodoTask] = []
        for snapshot in deleted {
            let task = TodoTask(
                title: snapshot.title, list: snapshot.listID.flatMap { lists[$0] }, sortOrder: snapshot.sortOrder,
                now: snapshot.createdAt)
            context.insert(task)
            task.notesMarkdown = snapshot.notesMarkdown
            task.priority = snapshot.priority
            task.dueDay = snapshot.dueDay
            task.dueMinute = snapshot.dueMinute
            task.durationMinutes = snapshot.durationMinutes
            task.reminderOffsetsData = snapshot.reminderOffsetsData
            task.recurrence = snapshot.recurrence
            task.isCompleted = snapshot.isCompleted
            task.completedAt = snapshot.completedAt
            task.tags = snapshot.tagIDs.compactMap { tags[$0] }
            for subtask in snapshot.subtasks {
                let copy = Subtask(title: subtask.title, sortOrder: subtask.sortOrder)
                context.insert(copy)
                copy.isCompleted = subtask.isCompleted
                copy.task = task
            }
            task.updatedAt = stamp
            for completion in completions where completion.taskID == snapshot.id { completion.taskID = task.id }
            restored.append(task)
        }
        try context.save()
        return restored
    }

    /// Sets the due day. Clearing it also clears the time and duration, which only mean something with a day.
    public func schedule(_ tasks: [TodoTask], on day: LocalDay?) throws {
        let stamp = now()
        for task in tasks {
            task.dueLocalDay = day
            if day == nil {
                task.dueMinute = nil
                task.durationMinutes = nil
            }
            task.updatedAt = stamp
        }
        try context.save()
    }

    /// Commits the schedule picker. Each task takes only the parts changed since `original` (see
    /// `ScheduleDraft.merged`); tasks whose schedule ends up the same aren't touched.
    public func applySchedule(_ draft: ScheduleDraft, editedFrom original: ScheduleDraft, to tasks: [TodoTask])
        throws
    {
        let stamp = now()
        var changed = false
        for task in tasks {
            let current = ScheduleDraft(task: task)
            let result = draft.merged(into: current, editedFrom: original)
            guard result != current else { continue }
            result.write(to: task)
            task.updatedAt = stamp
            changed = true
        }
        if changed { try context.save() }
    }

    public func setPriority(_ tasks: [TodoTask], to priority: Priority) throws {
        let stamp = now()
        for task in tasks {
            task.priorityLevel = priority
            task.updatedAt = stamp
        }
        try context.save()
    }

    public func move(_ tasks: [TodoTask], to list: TaskList?) throws {
        for task in tasks { try move(task, to: list) }
    }

    /// Adds `tag` to every task, or removes it from every task if they all have it already.
    public func toggleTag(_ tag: Tag, on tasks: [TodoTask]) throws {
        let allHaveIt = tasks.allSatisfy { $0.hasTag(tag) }
        let stamp = now()
        for task in tasks {
            if allHaveIt {
                task.tags?.removeAll { $0.persistentModelID == tag.persistentModelID }
            } else if !task.hasTag(tag) {
                task.tags = (task.tags ?? []) + [tag]
            }
            task.updatedAt = stamp
        }
        try context.save()
    }

    /// Adds `tag` to (`present: true`) or removes it from every task, whatever they had before. Unlike `toggleTag`,
    /// the result doesn't depend on the current state, which is what Siri and Shortcuts ("Tag Task") need. Tasks
    /// already in the asked-for state aren't touched.
    public func setTag(_ tag: Tag, on tasks: [TodoTask], present: Bool) throws {
        let stamp = now()
        var changed = false
        for task in tasks where task.hasTag(tag) != present {
            if present {
                task.tags = (task.tags ?? []) + [tag]
            } else {
                task.tags?.removeAll { $0.persistentModelID == tag.persistentModelID }
            }
            task.updatedAt = stamp
            changed = true
        }
        if changed { try context.save() }
    }

    /// Replaces a task's tags.
    public func setTags(_ tags: [Tag], on task: TodoTask) throws {
        task.tags = tags
        task.updatedAt = now()
        try context.save()
    }

    /// Copies a task with its tags and subtasks, placed right after the original.
    @discardableResult
    public func duplicate(_ task: TodoTask) throws -> TodoTask {
        let stamp = now()
        let siblings = try self.siblings(of: task)
        let next = siblings.first { $0.sortOrder > task.sortOrder }?.sortOrder
        let copy = TodoTask(
            title: task.title, list: task.list,
            sortOrder: SortOrder.between(task.sortOrder, next) ?? task.sortOrder + SortOrder.step / 2, now: stamp)
        context.insert(copy)
        copy.notesMarkdown = task.notesMarkdown
        copy.priority = task.priority
        copy.dueDay = task.dueDay
        copy.dueMinute = task.dueMinute
        copy.durationMinutes = task.durationMinutes
        copy.reminderOffsetsData = task.reminderOffsetsData
        copy.recurrence = task.recurrence
        copy.tags = task.tags ?? []
        for subtask in task.orderedSubtasks {
            let subtaskCopy = Subtask(title: subtask.title, sortOrder: subtask.sortOrder)
            context.insert(subtaskCopy)
            subtaskCopy.isCompleted = subtask.isCompleted
            subtaskCopy.task = copy
        }
        try context.save()
        return copy
    }

    /// Inserts a subtask right after `previous` (or at the end), as Return does in the editor.
    @discardableResult
    public func addSubtask(_ title: String, to task: TodoTask, after previous: Subtask?) throws -> Subtask {
        guard let previous else { return try addSubtask(title, to: task) }
        let next = task.orderedSubtasks.first { $0.sortOrder > previous.sortOrder }?.sortOrder
        let subtask = Subtask(
            title: title, sortOrder: SortOrder.between(previous.sortOrder, next) ?? previous.sortOrder)
        context.insert(subtask)
        subtask.task = task
        if SortOrder.between(previous.sortOrder, next) == nil {
            // Gap exhausted: renumber, then place after `previous`.
            let ordered = task.orderedSubtasks.filter { $0 !== subtask }
            let index = (ordered.firstIndex { $0 === previous } ?? ordered.count - 1) + 1
            SortOrder.move(subtask, to: index, in: ordered)
        }
        task.updatedAt = now()
        try context.save()
        return subtask
    }

    /// Checks every subtask. Doesn't complete the parent unless the auto-complete setting is on.
    public func completeAllSubtasks(of task: TodoTask) throws {
        for subtask in task.subtasks ?? [] { subtask.isCompleted = true }
        task.updatedAt = now()
        try context.save()
        if settings().autoCompleteParentWhenSubtasksDone, !task.isCompleted, !(task.subtasks ?? []).isEmpty {
            try complete(task)
        }
    }

    /// Open and completed tasks sharing `task`'s list (or the Inbox), in manual order.
    private func siblings(of task: TodoTask) throws -> [TodoTask] {
        if let list = task.list {
            return (list.tasks ?? []).sorted { $0.sortOrder < $1.sortOrder }
        }
        return try context.fetch(
            FetchDescriptor<TodoTask>(predicate: #Predicate { $0.list == nil }, sortBy: [SortDescriptor(\.sortOrder)]))
    }
}

extension TodoTask {
    public func hasTag(_ tag: Tag) -> Bool {
        (tags ?? []).contains { $0.persistentModelID == tag.persistentModelID }
    }
}

/// A task's state just before it was completed, for undo (see `TaskRepository.completeUndoably`).
public struct CompletionUndo: Hashable, Sendable {
    public let taskID: UUID
    public let title: String
    let dueDay: String?
    let recurrence: Data?
    let completedSubtaskIDs: Set<UUID>
    /// Checklist items record no completion history (D42).
    let recordedCompletion: Bool

    @MainActor
    init(task: TodoTask) {
        taskID = task.id
        title = task.title
        dueDay = task.dueDay
        recurrence = task.recurrence
        completedSubtaskIDs = Set((task.subtasks ?? []).filter(\.isCompleted).map(\.id))
        recordedCompletion = task.list?.isChecklist != true
    }
}

/// A deleted task's contents, kept by the undo stack. Plain values: the model object is gone after the delete.
public struct DeletedTask: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public var title: String
        public var isCompleted: Bool
        public var sortOrder: Double
    }

    public var id: UUID
    public var title: String
    public var notesMarkdown: String
    public var priority: Int
    public var dueDay: String?
    public var dueMinute: Int?
    public var durationMinutes: Int?
    public var reminderOffsetsData: Data?
    public var recurrence: Data?
    public var isCompleted: Bool
    public var completedAt: Date?
    public var listID: UUID?
    public var tagIDs: [UUID]
    public var subtasks: [Item]
    public var sortOrder: Double
    public var createdAt: Date

    @MainActor
    public init(_ task: TodoTask) {
        id = task.id
        title = task.title
        notesMarkdown = task.notesMarkdown
        priority = task.priority
        dueDay = task.dueDay
        dueMinute = task.dueMinute
        durationMinutes = task.durationMinutes
        reminderOffsetsData = task.reminderOffsetsData
        recurrence = task.recurrence
        isCompleted = task.isCompleted
        completedAt = task.completedAt
        listID = task.list?.id
        tagIDs = (task.tags ?? []).map(\.id)
        subtasks = task.orderedSubtasks.map {
            Item(title: $0.title, isCompleted: $0.isCompleted, sortOrder: $0.sortOrder)
        }
        sortOrder = task.sortOrder
        createdAt = task.createdAt
    }
}
