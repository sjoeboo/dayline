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

    /// - Parameters:
    ///   - now: The clock. The app passes `Date.init`; tests pass a fixed or stepping clock.
    ///   - recurrence: Handles completing repeating tasks, normally a `ScheduleRecurrenceAdvancer`.
    public init(
        context: ModelContext, now: @escaping () -> Date, recurrence: any RecurrenceAdvancing
    ) {
        self.context = context
        self.now = now
        self.recurrence = recurrence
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
        if !(task.isRepeating && recurrence.advance(task, completedAt: stamp)) {
            task.isCompleted = true
            task.completedAt = stamp
        }
        task.updatedAt = stamp
        try context.save()
    }

    public func uncomplete(_ task: TodoTask) throws {
        guard task.isCompleted else { return }
        task.isCompleted = false
        task.completedAt = nil
        task.updatedAt = now()
        try context.save()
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

    public func setSubtask(_ subtask: Subtask, completed: Bool) throws {
        try updateSubtask(subtask) { $0.isCompleted = completed }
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
