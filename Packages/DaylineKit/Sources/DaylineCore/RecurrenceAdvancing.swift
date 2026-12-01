import DaylineModels
import Foundation

/// Advances a repeating task to its next occurrence when it's completed (PROJECT.md D9, D10).
///
/// Return `true` if the task was rescheduled (it then stays incomplete), `false` to complete it normally.
/// The real implementation arrives with the recurrence engine (prompt 03).
@MainActor
public protocol RecurrenceAdvancing {
    func advance(_ task: TodoTask, completedAt: Date) -> Bool
}

/// Stub until prompt 03: repeating tasks complete like any other task.
public struct NoRecurrenceAdvancer: RecurrenceAdvancing {
    public init() {}

    public func advance(_ task: TodoTask, completedAt: Date) -> Bool { false }
}
