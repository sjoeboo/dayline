import DaylineModels
import DaylineRecurrence
import Foundation

/// Advances a repeating task to its next occurrence when it's completed (PROJECT.md D9, D10).
///
/// Return `true` if the task was rescheduled (it then stays incomplete), `false` to complete it normally.
@MainActor
public protocol RecurrenceAdvancing {
    func advance(_ task: TodoTask, completedAt: Date) -> Bool
}

/// The advancer: next occurrence by schedule (`every`, skipping an overdue backlog) or after completion (`every!`),
/// until an end date or count (`RecurrenceEngine.step`).
///
/// Keeps the due time and duration. Un-checks subtasks when `resetSubtasksOnRepeat` (a setting, default on).
public struct ScheduleRecurrenceAdvancer: RecurrenceAdvancing {
    public var calendar: Calendar
    public var dayEndsAtHour: Int
    public var resetSubtasksOnRepeat: Bool

    public init(
        calendar: Calendar, dayEndsAtHour: Int = LogicalDay.defaultDayEndsAtHour, resetSubtasksOnRepeat: Bool = true
    ) {
        self.calendar = calendar
        self.dayEndsAtHour = dayEndsAtHour
        self.resetSubtasksOnRepeat = resetSubtasksOnRepeat
    }

    public func advance(_ task: TodoTask, completedAt: Date) -> Bool {
        // Unreadable rule data completes the task rather than guessing at a schedule.
        guard let rule = task.recurrenceRule else { return false }
        let today = LogicalDay.today(now: completedAt, calendar: calendar, dayEndsAtHour: dayEndsAtHour)
        switch RecurrenceEngine.step(dueDay: task.dueLocalDay, rule: rule, today: today, calendar: calendar) {
        case .ended:
            // Last occurrence (end date or count reached): an ordinary completion.
            return false
        case .next(let day, let nextRule):
            task.dueLocalDay = day
            if nextRule != rule { task.recurrenceRule = nextRule }
        }
        task.isCompleted = false
        task.completedAt = nil
        if resetSubtasksOnRepeat {
            for subtask in task.subtasks ?? [] { subtask.isCompleted = false }
        }
        return true
    }
}
