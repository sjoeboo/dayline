import Foundation

/// The user's "day", which ends at a configurable hour instead of midnight (PROJECT.md D11, §5.6).
///
/// With the default `dayEndsAtHour` of 4, 01:30 on Tuesday still belongs to Monday. The shift compares the wall-clock
/// hour rather than subtracting a fixed interval, so DST transitions can't move the boundary.
public enum LogicalDay {
    public static let defaultDayEndsAtHour = 4

    /// The logical day containing `now` in `calendar.timeZone`. `dayEndsAtHour` is clamped to 0...23.
    public static func today(now: Date, calendar: Calendar, dayEndsAtHour: Int = defaultDayEndsAtHour) -> LocalDay {
        let endHour = min(max(dayEndsAtHour, 0), 23)
        let hour = LocalDay.gregorian(calendar.timeZone).component(.hour, from: now)
        let calendarDay = LocalDay(now, calendar: calendar)
        return hour < endHour ? calendarDay.adding(days: -1) : calendarDay
    }

    /// A task is overdue when its due day is before the logical today.
    public static func isOverdue(_ dueDay: LocalDay, today: LocalDay) -> Bool {
        dueDay < today
    }
}
