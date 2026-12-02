import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// A completion as a value, for `CompletionStats`.
public struct CompletionSnapshot: Hashable, Sendable {
    public var taskID: UUID?
    public var title: String
    public var completedAt: Date
    public var wasRepeating: Bool

    public init(taskID: UUID?, title: String, completedAt: Date, wasRepeating: Bool) {
        self.taskID = taskID
        self.title = title
        self.completedAt = completedAt
        self.wasRepeating = wasRepeating
    }

    @MainActor
    public init(_ completion: Completion) {
        self.init(
            taskID: completion.taskID, title: completion.title, completedAt: completion.completedAt,
            wasRepeating: completion.wasRepeating)
    }
}

/// Completion history summarised (D36). Days are logical days (the rollover hour applies), so a task finished at
/// 1 AM counts for the evening before.
public struct CompletionStats: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public let day: LocalDay
        public let count: Int
        public var id: LocalDay { day }
    }

    /// A repeating task's record in the window.
    public struct Habit: Equatable, Sendable, Identifiable {
        public let taskID: UUID
        public let title: String
        public let count: Int
        public let lastDone: LocalDay
        public var id: UUID { taskID }
    }

    /// The last `days` days, oldest first, ending today.
    public var recentDays: [Day]
    public var today: Int
    public var thisWeek: Int
    public var total: Int
    /// Consecutive days with a completion, ending today (or yesterday, if nothing is done yet today).
    public var currentStreak: Int
    public var bestStreak: Int
    /// Repeating tasks completed in the window, most often first.
    public var habits: [Habit]

    public init(
        _ completions: [CompletionSnapshot], today: LocalDay, calendar: Calendar,
        dayEndsAtHour: Int = LogicalDay.defaultDayEndsAtHour, days: Int = 14
    ) {
        let dayOf: (Date) -> LocalDay = {
            LogicalDay.today(now: $0, calendar: calendar, dayEndsAtHour: dayEndsAtHour)
        }
        var perDay: [LocalDay: Int] = [:]
        for completion in completions { perDay[dayOf(completion.completedAt), default: 0] += 1 }

        let window = max(days, 1)
        let first = today.adding(days: -(window - 1))
        recentDays = (0..<window).map { offset in
            let day = first.adding(days: offset)
            return Day(day: day, count: perDay[day] ?? 0)
        }
        self.today = perDay[today] ?? 0
        let weekStart = today.adding(days: -Weekday(today).position(inWeekStartingOn: calendar.firstWeekday))
        thisWeek = perDay.filter { $0.key >= weekStart && $0.key <= today }.values.reduce(0, +)
        total = completions.count

        // Streaks over the days that have completions.
        var streak = 0
        var cursor = perDay[today] != nil ? today : today.adding(days: -1)
        while perDay[cursor] != nil {
            streak += 1
            cursor = cursor.adding(days: -1)
        }
        currentStreak = streak
        var best = 0
        var run = 0
        var previous: LocalDay?
        for day in perDay.keys.sorted() {
            run = previous.map { $0.adding(days: 1) == day } == true ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        bestStreak = best

        var byTask: [UUID: (title: String, count: Int, last: LocalDay)] = [:]
        for completion in completions where completion.wasRepeating {
            guard let id = completion.taskID else { continue }
            let day = dayOf(completion.completedAt)
            guard day >= first, day <= today else { continue }
            var entry = byTask[id] ?? (completion.title, 0, day)
            entry.count += 1
            if day >= entry.last {
                entry.last = day
                entry.title = completion.title
            }
            byTask[id] = entry
        }
        habits = byTask.map {
            Habit(taskID: $0.key, title: $0.value.title, count: $0.value.count, lastDone: $0.value.last)
        }
        .sorted { ($0.count, $0.title) > ($1.count, $1.title) }
    }

    /// Completions from `since` on, for the stats window.
    public static func descriptor(since: Date) -> FetchDescriptor<Completion> {
        FetchDescriptor(predicate: #Predicate { $0.completedAt >= since })
    }
}
