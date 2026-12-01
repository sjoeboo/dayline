import DaylineRecurrence
import Foundation

/// Short English labels for highlighted tokens. UI localization comes later (PROJECT.md §6).
enum DisplayText {
    static func describe(
        _ candidate: Candidate, resolvedRule: RecurrenceRule?, today: LocalDay, calendar: Calendar
    ) -> String {
        switch candidate.value {
        case .date(let day, let minute):
            let dayText = date(day, today: today)
            return minute.map { "\(dayText), \(time($0))" } ?? dayText
        case .time(let minute, let duration):
            return duration.map { "\(time(minute)), \(self.duration($0))" } ?? time(minute)
        case .duration(let minutes):
            return duration(minutes)
        case .recurrence(let rule):
            return RecurrenceFormatter.summary(for: resolvedRule ?? rule, calendar: calendar)
        case .list(let name):
            return "#\(name)"
        case .tag(let name):
            return "@\(name)"
        case .priority(let priority):
            switch priority {
            case .low: return "Low priority"
            case .medium: return "Medium priority"
            case .high: return "High priority"
            }
        }
    }

    static func date(_ day: LocalDay, today: LocalDay) -> String {
        switch today.days(until: day) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default:
            let weekday = RecurrenceFormatter.shortName(Weekday(day))
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            let base = "\(weekday), \(months[day.month - 1]) \(day.day)"
            return day.year == today.year ? base : "\(base), \(day.year)"
        }
    }

    /// "6:00 AM", "12:30 PM".
    static func time(_ minutes: Int) -> String {
        let hour24 = minutes / 60
        let minute = minutes % 60
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return "\(hour12):\(minute < 10 ? "0" : "")\(minute) \(hour24 < 12 ? "AM" : "PM")"
    }

    /// "15 min", "1 hr", "1 hr 30 min".
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) hr"
        default: return "\(hours) hr \(rest) min"
        }
    }
}
