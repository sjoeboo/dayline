import DaylineModels
import Foundation

/// The ring at the top of Today (D48): what's done today against what's still due (today and overdue).
public struct TodayProgress: Equatable, Sendable {
    public var done: Int
    public var remaining: Int
    /// The durations of the remaining tasks that have one.
    public var plannedMinutes: Int

    public init(done: Int, remaining: Int, plannedMinutes: Int = 0) {
        self.done = max(done, 0)
        self.remaining = max(remaining, 0)
        self.plannedMinutes = max(plannedMinutes, 0)
    }

    /// - Parameters:
    ///   - open: Today's open tasks, overdue included.
    ///   - doneToday: Completions on the logical day (`CompletionStats.today`).
    public init(open: [TodoTask], doneToday: Int) {
        self.init(
            done: doneToday,
            remaining: open.count {
                !$0.isCompleted
            },
            plannedMinutes: open.reduce(0) { $0 + ($1.isCompleted ? 0 : TaskCardMetrics.duration(of: $1) ?? 0) })
    }

    public var total: Int { done + remaining }
    /// 0 with nothing due and nothing done; 1 once everything due is done.
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    public var isClear: Bool { remaining == 0 && done > 0 }
}

/// Sizes for the task cards (D48).
public enum TaskCardMetrics {
    /// Durations count only on timed tasks, as in the timeline.
    public static func duration(of task: TodoTask) -> Int? {
        guard task.dueTime != nil, let minutes = task.durationMinutes, minutes > 0 else { return nil }
        return minutes
    }

    /// Points to add to a card so a long block looks long: nothing up to 15 minutes, then 6 points per quarter hour,
    /// up to 3 hours.
    public static func extraHeight(durationMinutes: Int?) -> Double {
        guard let minutes = durationMinutes else { return 0 }
        let quarters = (min(minutes, 180) - 15) / 15
        return Double(max(quarters, 0)) * 6
    }
}
