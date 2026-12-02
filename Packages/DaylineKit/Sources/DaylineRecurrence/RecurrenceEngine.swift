import Foundation

/// Computes occurrences of a `RecurrenceRule` over floating `LocalDay`s (PROJECT.md §5.5).
///
/// Pure and deterministic: no clock, no SwiftData. The only thing taken from `calendar` is `firstWeekday`, which
/// decides how days group into weeks for weekly rules with an interval.
///
/// A series is anchored on a known occurrence (normally the task's current due day). For weekly rules, the week
/// containing the anchor is an "on" week, and every `interval`-th week after it is too.
public enum RecurrenceEngine {
    /// The first occurrence strictly after `day`, treating `day` as the anchor occurrence.
    public static func nextOccurrence(after day: LocalDay, rule: RecurrenceRule, calendar: Calendar) -> LocalDay {
        let rule = rule.resolved(anchor: day)
        switch rule.frequency {
        case .daily:
            return day.adding(days: rule.interval)
        case .weekly:
            return nextWeekly(after: day, rule: rule, firstWeekday: calendar.firstWeekday)
        case .monthly:
            return nextMonthly(after: day, rule: rule)
        case .yearly:
            return nextYearly(after: day, rule: rule)
        }
    }

    /// The next `count` occurrences strictly after `day`, with `day` as the anchor occurrence (repeat previews).
    public static func occurrences(
        after day: LocalDay, rule: RecurrenceRule, count: Int, calendar: Calendar
    ) -> [LocalDay] {
        let rule = rule.resolved(anchor: day)
        var result: [LocalDay] = []
        var current = day
        for _ in 0..<max(count, 0) {
            current = nextOccurrence(after: current, rule: rule, calendar: calendar)
            result.append(current)
        }
        return result
    }

    /// The first occurrence on or after `target`, walking forward from `anchor` (a known occurrence) so weekly
    /// interval parity is kept. Returns `anchor` itself if it's already on or after `target`.
    public static func firstOccurrence(
        onOrAfter target: LocalDay, startingFrom anchor: LocalDay, rule: RecurrenceRule, calendar: Calendar
    ) -> LocalDay {
        let rule = rule.resolved(anchor: anchor)
        var day = anchor
        if rule.frequency == .daily, day < target {
            // Jump straight there instead of stepping one interval at a time.
            let periods = (day.days(until: target) + rule.interval - 1) / rule.interval
            return day.adding(days: periods * rule.interval)
        }
        while day < target {
            day = nextOccurrence(after: day, rule: rule, calendar: calendar)
        }
        return day
    }

    /// Whether `day` falls on the rule's pattern (weekday, day of month, date), ignoring interval phase.
    public static func isOccurrence(_ day: LocalDay, of rule: RecurrenceRule) -> Bool {
        let rule = rule.resolved(anchor: day)
        switch rule.frequency {
        case .daily:
            return true
        case .weekly:
            return rule.weekdays?.contains(Weekday(day)) ?? true
        case .monthly:
            return occurrence(of: rule.monthly ?? .dayOfMonth(day.day), year: day.year, month: day.month) == day
        case .yearly:
            let date = rule.yearly ?? RecurrenceRule.YearlyDate(month: day.month, day: day.day)
            return day.month == date.month
                && day.day == min(date.day, LocalDay.daysInMonth(year: day.year, month: date.month))
        }
    }

    /// The first day on or after `target` that matches the rule, with the series anchored on `anchor`. Unlike
    /// `firstOccurrence`, `anchor` only counts if it matches the pattern itself.
    public static func firstMatchingOccurrence(
        onOrAfter target: LocalDay, anchor: LocalDay, rule: RecurrenceRule, calendar: Calendar
    ) -> LocalDay {
        let start =
            isOccurrence(anchor, of: rule) ? anchor : nextOccurrence(after: anchor, rule: rule, calendar: calendar)
        return firstOccurrence(onOrAfter: target, startingFrom: start, rule: rule, calendar: calendar)
    }

    /// The new due day when a repeating task is completed (D9, "every" semantics).
    ///
    /// - Not overdue: the next occurrence after the current due day.
    /// - Overdue: the first occurrence on or after `today`, keeping the series' rhythm.
    /// - No due day: the series starts from `today`, so the next occurrence after it.
    public static func advance(
        dueDay: LocalDay?, rule: RecurrenceRule, today: LocalDay, calendar: Calendar
    ) -> LocalDay {
        let base = dueDay ?? today
        let next = nextOccurrence(after: base, rule: rule, calendar: calendar)
        guard next < today else { return next }
        return firstOccurrence(onOrAfter: today, startingFrom: next, rule: rule, calendar: calendar)
    }

    /// What completing a repeating task does, honouring `mode` and `end` (D9, extended in D35).
    public enum Step: Equatable, Sendable {
        /// The task moves to `day`; `rule` is the rule to store (a `.count` end counts down).
        case next(day: LocalDay, rule: RecurrenceRule)
        /// The series is over: the task just stays completed.
        case ended
    }

    /// - `.fromSchedule`: `advance` (next occurrence by the calendar, skipping an overdue backlog).
    /// - `.fromCompletion`: one interval after the completion day (`today`): days, weeks, months or years. Weekday,
    ///   day-of-month and date parts are ignored, as "every! 3 days" means "3 days after I last did it".
    /// - `.until(day)`: ends once the next occurrence would be after `day`.
    /// - `.count(n)`: `n` occurrences left, this one included; ends at the last, otherwise stores `n - 1`.
    public static func step(
        dueDay: LocalDay?, rule: RecurrenceRule, today: LocalDay, calendar: Calendar
    ) -> Step {
        var nextRule = rule
        if case .count(let remaining) = rule.end {
            guard remaining > 1 else { return .ended }
            nextRule.end = .count(remaining - 1)
        }
        let next: LocalDay
        switch rule.mode {
        case .fromSchedule: next = advance(dueDay: dueDay, rule: rule, today: today, calendar: calendar)
        case .fromCompletion: next = afterCompletion(today, rule: rule)
        }
        if case .until(let last) = rule.end, next > last { return .ended }
        return .next(day: next, rule: nextRule)
    }

    /// One interval after `day`, for `.fromCompletion`.
    public static func afterCompletion(_ day: LocalDay, rule: RecurrenceRule) -> LocalDay {
        switch rule.frequency {
        case .daily: day.adding(days: rule.interval)
        case .weekly: day.adding(days: 7 * rule.interval)
        case .monthly: day.adding(months: rule.interval)
        case .yearly: day.adding(months: 12 * rule.interval)
        }
    }

    // MARK: - Weekly

    private static func nextWeekly(after day: LocalDay, rule: RecurrenceRule, firstWeekday: Int) -> LocalDay {
        let weekdays = rule.weekdays ?? [Weekday(day)]
        let weekStart = day.adding(days: -Weekday(day).position(inWeekStartingOn: firstWeekday))

        // Later days in the anchor's own week.
        var candidate = day.adding(days: 1)
        while candidate < weekStart.adding(days: 7) {
            if weekdays.contains(Weekday(candidate)) { return candidate }
            candidate = candidate.adding(days: 1)
        }
        // First matching day in the next "on" week.
        let nextWeekStart = weekStart.adding(days: 7 * rule.interval)
        for offset in 0..<7 {
            let candidate = nextWeekStart.adding(days: offset)
            if weekdays.contains(Weekday(candidate)) { return candidate }
        }
        // Only reachable at the end of the calendar (dates saturate at 9999-12-31): no later day exists.
        return day.adding(days: 7 * rule.interval)
    }

    // MARK: - Monthly

    private static func nextMonthly(after day: LocalDay, rule: RecurrenceRule) -> LocalDay {
        let pattern = rule.monthly ?? .dayOfMonth(day.day)
        // The anchor's month counts as period 0; one later period always has an occurrence.
        for period in 0...1 {
            let (year, month) = addMonths(rule.interval * period, toYear: day.year, month: day.month)
            let candidate = occurrence(of: pattern, year: year, month: month)
            if candidate > day { return candidate }
        }
        // Only at the end of the calendar, where dates saturate.
        return day.adding(days: 1)
    }

    /// The day `pattern` falls on in the given month.
    static func occurrence(of pattern: RecurrenceRule.MonthlyPattern, year: Int, month: Int) -> LocalDay {
        let length = LocalDay.daysInMonth(year: year, month: month)
        switch pattern {
        case .dayOfMonth(let day):
            return LocalDay(clampedYear: year, month: month, day: min(day, length))
        case .ordinalWeekday(let ordinal, let weekday):
            if ordinal < 0 {
                let last = LocalDay(clampedYear: year, month: month, day: length)
                let back = (Weekday(last).rawValue - weekday.rawValue + 7) % 7
                return last.adding(days: -back)
            }
            let first = LocalDay(clampedYear: year, month: month, day: 1)
            let forward = (weekday.rawValue - Weekday(first).rawValue + 7) % 7
            return first.adding(days: forward + 7 * (ordinal - 1))
        }
    }

    private static func addMonths(_ months: Int, toYear year: Int, month: Int) -> (Int, Int) {
        let zeroBased = year * 12 + (month - 1) + months
        return (zeroBased / 12, zeroBased % 12 + 1)
    }

    // MARK: - Yearly

    private static func nextYearly(after day: LocalDay, rule: RecurrenceRule) -> LocalDay {
        let date = rule.yearly ?? RecurrenceRule.YearlyDate(month: day.month, day: day.day)
        for period in 0...1 {
            let year = day.year + rule.interval * period
            // Feb 29 (or any day past month end) clamps to the month's last day.
            let candidate = LocalDay(
                clampedYear: year, month: date.month,
                day: min(date.day, LocalDay.daysInMonth(year: year, month: date.month)))
            if candidate > day { return candidate }
        }
        // Only at the end of the calendar, where dates saturate.
        return day.adding(days: 1)
    }
}
