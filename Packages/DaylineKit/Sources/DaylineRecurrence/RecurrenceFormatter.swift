import Foundation

/// Human-readable summaries of a rule: "Every weekday", "Every 2 weeks on Mon, Thu", "Monthly on the last Friday",
/// "Every year on Dec 12".
///
/// English only in v1 (PROJECT.md §6), like the parser. Weekday lists follow `calendar.firstWeekday`.
public enum RecurrenceFormatter {
    /// - Parameter anchor: Fills parts the rule leaves to the due day (see `RecurrenceRule.resolved`).
    public static func summary(for rule: RecurrenceRule, anchor: LocalDay? = nil, calendar: Calendar) -> String {
        var text =
            rule.mode == .fromCompletion ? afterCompletionSummary(rule) : base(rule, anchor: anchor, calendar: calendar)
        switch rule.end {
        case .never: break
        case .until(let day): text += ", until \(monthNames[day.month - 1]) \(day.day), \(day.year)"
        case .count(let n): text += n == 1 ? ", 1 more time" : ", \(n) more times"
        }
        return text
    }

    /// "Every 3 days after completion", "Every week after completion".
    private static func afterCompletionSummary(_ rule: RecurrenceRule) -> String {
        let n = rule.interval
        let unit: String
        switch rule.frequency {
        case .daily: unit = n == 1 ? "day" : "\(n) days"
        case .weekly: unit = n == 1 ? "week" : "\(n) weeks"
        case .monthly: unit = n == 1 ? "month" : "\(n) months"
        case .yearly: unit = n == 1 ? "year" : "\(n) years"
        }
        return "Every \(unit) after completion"
    }

    private static func base(_ rule: RecurrenceRule, anchor: LocalDay?, calendar: Calendar) -> String {
        let rule = anchor.map(rule.resolved(anchor:)) ?? rule
        let n = rule.interval
        switch rule.frequency {
        case .daily:
            return n == 1 ? "Every day" : "Every \(n) days"

        case .weekly:
            let weekdays = rule.weekdays ?? []
            if n == 1, weekdays == Weekday.workdays { return "Every weekday" }
            if n == 1, weekdays == Weekday.weekend { return "Every weekend" }
            if n == 1, weekdays.count == 7 { return "Every day" }
            let prefix = n == 1 ? "Weekly" : "Every \(n) weeks"
            guard !weekdays.isEmpty else { return prefix }
            let ordered = weekdays.sorted {
                $0.position(inWeekStartingOn: calendar.firstWeekday)
                    < $1.position(inWeekStartingOn: calendar.firstWeekday)
            }
            return "\(prefix) on \(ordered.map(shortName).joined(separator: ", "))"

        case .monthly:
            let prefix = n == 1 ? "Monthly" : "Every \(n) months"
            guard let pattern = rule.monthly else { return prefix }
            switch pattern {
            case .dayOfMonth(let day):
                return "\(prefix) on the \(ordinalNumber(day))"
            case .ordinalWeekday(let ordinal, let weekday):
                return "\(prefix) on the \(ordinalWord(ordinal)) \(fullName(weekday))"
            }

        case .yearly:
            let prefix = n == 1 ? "Every year" : "Every \(n) years"
            guard let date = rule.yearly else { return prefix }
            return "\(prefix) on \(monthNames[date.month - 1]) \(date.day)"
        }
    }

    public static func shortName(_ weekday: Weekday) -> String {
        ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][weekday.rawValue - 1]
    }

    public static func fullName(_ weekday: Weekday) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][weekday.rawValue - 1]
    }

    /// 1st, 2nd, 3rd, 4th, 11th, 12th, 13th, 21st, 22nd, 23rd, 31st.
    public static func ordinalNumber(_ number: Int) -> String {
        let suffix: String
        switch (number % 10, number % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(number)\(suffix)"
    }

    static func ordinalWord(_ ordinal: Int) -> String {
        switch ordinal {
        case 1: "first"
        case 2: "second"
        case 3: "third"
        case 4: "fourth"
        default: "last"
        }
    }

    private static let monthNames = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]
}
