import DaylineRecurrence
import Foundation

/// Maps an iCalendar RRULE (as TickTick exports it) onto `RecurrenceRule` where Dayline can represent it.
enum RRuleMapper {
    struct Mapping: Equatable {
        var rule: RecurrenceRule
        /// Parts that were understood but can't be honoured yet (end dates and counts, D9).
        var notes: [String]
    }

    /// nil when the rule uses something Dayline can't repeat by (hourly, BYSETPOS lists, several months, …).
    static func map(_ text: String) -> Mapping? {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.uppercased().hasPrefix("RRULE:") || !$0.contains(":") } ?? ""
        let body = line.uppercased().hasPrefix("RRULE:") ? String(line.dropFirst(6)) : line
        var parts: [String: String] = [:]
        for pair in body.split(separator: ";") {
            let kv = pair.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { return nil }
            parts[kv[0].uppercased()] = kv[1].uppercased()
        }
        guard let freq = parts.removeValue(forKey: "FREQ") else { return nil }
        let interval = parts.removeValue(forKey: "INTERVAL").flatMap(Int.init) ?? 1
        guard interval >= 1 else { return nil }
        var notes: [String] = []
        var end = RecurrenceRule.End.never
        if let count = parts.removeValue(forKey: "COUNT").flatMap(Int.init) {
            end = .count(count)
            notes.append("ends after \(count) times")
        }
        if let until = parts.removeValue(forKey: "UNTIL") {
            let digits = until.prefix(8)
            if digits.count == 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)),
                let day = Int(digits.suffix(2)), let localDay = LocalDay(year: year, month: month, day: day)
            {
                end = .until(localDay)
                notes.append("ends on \(localDay.string)")
            }
        }
        // Harmless or TickTick-specific extras.
        for key in ["WKST", "TT_SKIP", "TT_TIMES"] { parts.removeValue(forKey: key) }

        let byDay = parts.removeValue(forKey: "BYDAY")
        let byMonthDay = parts.removeValue(forKey: "BYMONTHDAY")
        let byMonth = parts.removeValue(forKey: "BYMONTH")
        let bySetPos = parts.removeValue(forKey: "BYSETPOS")
        guard parts.isEmpty else { return nil }

        var rule: RecurrenceRule
        switch freq {
        case "DAILY":
            guard byDay == nil, byMonthDay == nil, byMonth == nil, bySetPos == nil else { return nil }
            rule = RecurrenceRule(frequency: .daily, interval: interval)
        case "WEEKLY":
            guard byMonthDay == nil, byMonth == nil, bySetPos == nil else { return nil }
            let days = try? byDay.map(weekdays)
            if byDay != nil, days == nil { return nil }
            rule = RecurrenceRule(frequency: .weekly, interval: interval, weekdays: days ?? nil)
        case "MONTHLY":
            guard byMonth == nil else { return nil }
            if let byMonthDay {
                guard byDay == nil, bySetPos == nil, let day = Int(byMonthDay), day != 0, !byMonthDay.contains(",")
                else { return nil }
                // -1 is "last day": day 31 clamps to the month's last day.
                guard day > 0 || day == -1 else { return nil }
                rule = .monthly(.dayOfMonth(day > 0 ? day : 31), every: interval)
            } else if let byDay {
                guard let pattern = ordinalWeekday(byDay, setPos: bySetPos) else { return nil }
                rule = .monthly(pattern, every: interval)
            } else {
                guard bySetPos == nil else { return nil }
                rule = RecurrenceRule(frequency: .monthly, interval: interval)
            }
        case "YEARLY":
            guard byDay == nil, bySetPos == nil else { return nil }
            if let byMonth, let byMonthDay {
                guard let month = Int(byMonth), let day = Int(byMonthDay), (1...12).contains(month), day > 0 else {
                    return nil
                }
                rule = .yearly(month: month, day: day, every: interval)
            } else {
                guard byMonth == nil, byMonthDay == nil else { return nil }
                rule = RecurrenceRule(frequency: .yearly, interval: interval)
            }
        default:
            return nil
        }
        rule.end = end
        return Mapping(rule: rule, notes: notes)
    }

    private struct Unsupported: Error {}

    private static let codes: [String: Weekday] = [
        "SU": .sunday, "MO": .monday, "TU": .tuesday, "WE": .wednesday, "TH": .thursday, "FR": .friday,
        "SA": .saturday,
    ]

    private static func weekdays(_ list: String) throws -> Set<Weekday>? {
        var result = Set<Weekday>()
        for code in list.split(separator: ",") {
            guard let day = codes[String(code)] else { throw Unsupported() }
            result.insert(day)
        }
        return result.isEmpty ? nil : result
    }

    /// "2MO", "-1FR", or "MO" with BYSETPOS=2.
    private static func ordinalWeekday(_ byDay: String, setPos: String?) -> RecurrenceRule.MonthlyPattern? {
        guard !byDay.contains(","), byDay.count >= 2 else { return nil }
        let code = String(byDay.suffix(2))
        guard let weekday = codes[code] else { return nil }
        let prefix = String(byDay.dropLast(2))
        let ordinal: Int?
        if prefix.isEmpty {
            ordinal = setPos.flatMap(Int.init)
        } else {
            guard setPos == nil else { return nil }
            ordinal = Int(prefix.replacingOccurrences(of: "+", with: ""))
        }
        guard let ordinal, ordinal == -1 || (1...4).contains(ordinal) else { return nil }
        return .ordinalWeekday(ordinal: ordinal, weekday: weekday)
    }
}
