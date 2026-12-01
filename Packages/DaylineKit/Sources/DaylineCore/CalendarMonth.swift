import DaylineRecurrence

/// One month of the schedule picker's grid (PROJECT.md §5.3). Floating and Gregorian, like `LocalDay`.
public struct CalendarMonth: Hashable, Sendable, Comparable {
    public let year: Int
    public let month: Int

    /// Always six weeks, so the grid keeps its height as the user pages through months.
    public static let weekCount = 6

    public init(containing day: LocalDay) {
        year = day.year
        month = day.month
    }

    public var firstDay: LocalDay { LocalDay(year: year, month: month, day: 1)! }

    public func adding(months: Int) -> CalendarMonth { CalendarMonth(containing: firstDay.adding(months: months)) }

    public func contains(_ day: LocalDay) -> Bool { day.year == year && day.month == month }

    /// Six rows of seven days, starting on `firstWeekday` (1 = Sunday … 7 = Saturday). The first row contains the
    /// 1st; leading and trailing cells come from the neighbouring months.
    public func weeks(firstWeekday: Int) -> [[LocalDay]] {
        let lead = Weekday(firstDay).position(inWeekStartingOn: firstWeekday)
        let start = firstDay.adding(days: -lead)
        return (0..<Self.weekCount).map { week in
            (0..<7).map { start.adding(days: week * 7 + $0) }
        }
    }

    /// The weekdays in column order for a week starting on `firstWeekday`.
    public static func weekdayColumns(firstWeekday: Int) -> [Weekday] {
        (0..<7).map { Weekday(rawValue: (firstWeekday - 1 + $0) % 7 + 1)! }
    }

    public static func < (lhs: CalendarMonth, rhs: CalendarMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}
