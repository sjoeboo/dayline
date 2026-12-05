import DaylineCore
import DaylineModels
import DaylineRecurrence
import Foundation

/// Locale-aware labels for floating due dates. Conversion to `Date` happens only here, at the UI edge.
enum DueText {
    static func day(_ day: LocalDay, today: LocalDay, calendar: Calendar) -> String {
        switch today.days(until: day) {
        case 0: return String(localized: "Today")
        case 1: return String(localized: "Tomorrow")
        case -1: return String(localized: "Yesterday")
        default:
            let date = day.startDate(in: calendar)
            let style = Date.FormatStyle(calendar: calendar).weekday(.abbreviated).month(.abbreviated).day()
            return day.year == today.year
                ? date.formatted(style)
                : date.formatted(style.year())
        }
    }

    static func time(_ time: TimeOfDay, on day: LocalDay, calendar: Calendar) -> String {
        day.date(at: time, in: calendar).formatted(Date.FormatStyle(calendar: calendar).hour().minute())
    }

    /// "10:00 – 10:45 AM", in the locale's interval style.
    static func timeRange(_ start: TimeOfDay, _ end: TimeOfDay, on day: LocalDay, calendar: Calendar) -> String {
        let range = day.date(at: start, in: calendar)..<day.date(at: end, in: calendar)
        var style = Date.IntervalFormatStyle(timeZone: calendar.timeZone).hour().minute()
        style.calendar = calendar
        return range.formatted(style)
    }

    static func summary(for task: TodoTask, today: LocalDay, calendar: Calendar) -> String? {
        guard let day = task.dueLocalDay else { return nil }
        let dayText = self.day(day, today: today, calendar: calendar)
        guard let time = task.dueTime else { return dayText }
        // A timed task with a duration shows its range (D48), as its row does; past midnight, just the start.
        if let minutes = TaskCardMetrics.duration(of: task), let end = TimeOfDay(minutes: time.minutes + minutes) {
            return "\(dayText), \(timeRange(time, end, on: day, calendar: calendar))"
        }
        return "\(dayText), \(self.time(time, on: day, calendar: calendar))"
    }
}
