import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// `FetchDescriptor` builders for the smart lists (PROJECT.md §5.1). Pass them to `@Query` or `ModelContext.fetch`.
///
/// Day filters compare `dueDay` strings: `yyyy-MM-dd` sorts the same as the dates it encodes. Callers pass the
/// logical today from `LogicalDay.today(now:calendar:dayEndsAtHour:)`; nothing here reads the clock.
public enum TaskQueries {
    /// Manual order.
    public static let manualOrder = [SortDescriptor(\TodoTask.sortOrder)]
    /// Date order: by day, all-day before timed, then manual order.
    public static let dueOrder = [
        SortDescriptor(\TodoTask.dueDay), SortDescriptor(\TodoTask.dueMinute), SortDescriptor(\TodoTask.sortOrder),
    ]

    /// Open tasks with no date, for the agenda's Unscheduled tray (newest first, capped). Checklists (D42) are left
    /// out: groceries aren't waiting for a slot in the day.
    public static func unscheduled(limit: Int = 200) -> FetchDescriptor<TodoTask> {
        let checklist = ListKind.checklist.rawValue
        var descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { task in
                !task.isCompleted && task.dueDay == nil && (task.list == nil || task.list?.kind != checklist)
            },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return descriptor
    }

    public static func inbox() -> FetchDescriptor<TodoTask> {
        FetchDescriptor(predicate: #Predicate { !$0.isCompleted && $0.list == nil }, sortBy: manualOrder)
    }

    /// Open tasks in `list`.
    public static func tasks(in list: TaskList) -> FetchDescriptor<TodoTask> {
        tasks(inListWithID: list.id)
    }

    /// Open tasks in the list with this `id`.
    public static func tasks(inListWithID id: UUID) -> FetchDescriptor<TodoTask> {
        let listID: UUID? = id
        return FetchDescriptor(
            predicate: #Predicate { !$0.isCompleted && $0.list?.id == listID }, sortBy: manualOrder)
    }

    /// Open tasks tagged with `tag`.
    public static func tasks(taggedWith tag: Tag) -> FetchDescriptor<TodoTask> {
        tasks(taggedWithID: tag.id)
    }

    /// Open tasks tagged with the tag whose `id` this is.
    public static func tasks(taggedWithID tagID: UUID) -> FetchDescriptor<TodoTask> {
        return FetchDescriptor(
            predicate: #Predicate { task in
                !task.isCompleted
                    && (task.tags.flatMap { tags in tags.contains(where: { $0.id == tagID }) } ?? false)
            },
            sortBy: manualOrder)
    }

    /// Today: open tasks due on `today` or earlier (overdue included).
    public static func today(_ today: LocalDay) -> FetchDescriptor<TodoTask> {
        let end = today.string
        return FetchDescriptor(
            predicate: #Predicate { task in
                !task.isCompleted && task.dueDay != nil && (task.dueDay ?? "") <= end
            },
            sortBy: dueOrder)
    }

    /// Open tasks due before `today`.
    public static func overdue(_ today: LocalDay) -> FetchDescriptor<TodoTask> {
        let end = today.string
        return FetchDescriptor(
            predicate: #Predicate { task in
                !task.isCompleted && task.dueDay != nil && (task.dueDay ?? "") < end
            },
            sortBy: dueOrder)
    }

    /// Open tasks due in `[today, today + days)`, default 14 days. Overdue tasks aren't included.
    public static func upcoming(from today: LocalDay, days: Int = 14) -> FetchDescriptor<TodoTask> {
        let start = today.string
        let end = today.adding(days: days).string
        return FetchDescriptor(
            predicate: #Predicate { task in
                !task.isCompleted && (task.dueDay ?? "") >= start && (task.dueDay ?? "") < end
            },
            sortBy: dueOrder)
    }

    /// Completed tasks, most recent first.
    /// The Completed list shows the most recent completions only; it would otherwise grow without bound.
    public static let completedLimit = 500

    /// Checked checklist items (D42) stay in their own list instead.
    public static func completed() -> FetchDescriptor<TodoTask> {
        let checklist = ListKind.checklist.rawValue
        var descriptor = FetchDescriptor<TodoTask>(
            predicate: #Predicate { task in
                task.isCompleted && (task.list == nil || task.list?.kind != checklist)
            },
            sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
        descriptor.fetchLimit = completedLimit
        return descriptor
    }
}

extension TaskQueries {
    /// All open tasks, by date then manual order (undated last).
    public static func allOpen() -> FetchDescriptor<TodoTask> {
        FetchDescriptor(predicate: #Predicate { !$0.isCompleted }, sortBy: dueOrder)
    }

    /// The query behind a sidebar selection.
    ///
    /// With `includeCompleted`, the Inbox, lists, tags and All also return completed tasks (open ones first is up
    /// to the caller, see `TaskGrouping.partitionCompleted`). Today, Upcoming and Completed are unaffected.
    public static func descriptor(
        for selection: SidebarSelection, today: LocalDay, includeCompleted: Bool = false
    ) -> FetchDescriptor<TodoTask> {
        switch selection {
        case .smart(.inbox):
            includeCompleted
                ? FetchDescriptor(predicate: #Predicate { $0.list == nil }, sortBy: manualOrder) : inbox()
        case .smart(.today): self.today(today)
        case .smart(.upcoming): upcoming(from: today)
        case .smart(.all):
            includeCompleted ? FetchDescriptor(sortBy: dueOrder) : allOpen()
        case .smart(.completed): completed()
        case .list(let id):
            includeCompleted ? anyTasks(inListWithID: id) : tasks(inListWithID: id)
        case .tag(let id):
            includeCompleted ? anyTasks(taggedWithID: id) : tasks(taggedWithID: id)
        case .agenda:
            // The agenda fetches by date range (`agenda(from:to:)`); as a plain list it's Today.
            self.today(today)
        }
    }

    /// Open and completed tasks in a list.
    public static func anyTasks(inListWithID id: UUID) -> FetchDescriptor<TodoTask> {
        let listID: UUID? = id
        return FetchDescriptor(predicate: #Predicate { $0.list?.id == listID }, sortBy: manualOrder)
    }

    /// Open and completed tasks with a tag.
    public static func anyTasks(taggedWithID tagID: UUID) -> FetchDescriptor<TodoTask> {
        FetchDescriptor(
            predicate: #Predicate { task in
                task.tags.flatMap { tags in tags.contains(where: { $0.id == tagID }) } ?? false
            },
            sortBy: manualOrder)
    }
}
