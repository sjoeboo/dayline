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

    /// Open tasks with no list.
    public static func inbox() -> FetchDescriptor<TodoTask> {
        FetchDescriptor(predicate: #Predicate { !$0.isCompleted && $0.list == nil }, sortBy: manualOrder)
    }

    /// Open tasks in `list`.
    public static func tasks(in list: TaskList) -> FetchDescriptor<TodoTask> {
        let listID: UUID? = list.id
        return FetchDescriptor(
            predicate: #Predicate { !$0.isCompleted && $0.list?.id == listID }, sortBy: manualOrder)
    }

    /// Open tasks tagged with `tag`.
    public static func tasks(taggedWith tag: Tag) -> FetchDescriptor<TodoTask> {
        let tagID = tag.id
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
    public static func completed() -> FetchDescriptor<TodoTask> {
        FetchDescriptor(
            predicate: #Predicate { $0.isCompleted }, sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
    }
}
