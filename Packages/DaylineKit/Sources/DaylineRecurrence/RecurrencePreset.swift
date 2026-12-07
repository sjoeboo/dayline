/// The quick choices in the repeat picker (PROJECT.md §5.5). Each preset builds a fully explicit rule from the
/// task's due day, so it can be recognized again with `matching(_:dueDay:)`.
public enum RecurrencePreset: String, CaseIterable, Sendable {
    case daily
    case weekdays
    /// Saturday and Sunday.
    case weekends
    /// Weekly on the due day's weekday.
    case weekly
    /// Every 2 weeks on the due day's weekday.
    case biweekly
    /// Monthly on the due day's day of month.
    case monthlyByDate
    /// Monthly on the due day's position, e.g. "the second Tuesday" (a 5th occurrence becomes "the last").
    case monthlyByWeekday
    /// Yearly on the due day's month and day.
    case yearly
    /// Anything else; the UI edits the rule directly.
    case custom

    /// The rule for this preset anchored on `dueDay`; nil for `.custom`.
    public func rule(for dueDay: LocalDay) -> RecurrenceRule? {
        let weekday = Weekday(dueDay)
        switch self {
        case .daily: return .daily
        case .weekdays: return .everyWeekday
        case .weekends: return .everyWeekend
        case .weekly: return .weekly(on: [weekday])
        case .biweekly: return .weekly(on: [weekday], every: 2)
        case .monthlyByDate: return .monthly(.dayOfMonth(dueDay.day))
        case .monthlyByWeekday: return .monthly(.ordinalWeekday(ordinal: Self.ordinal(of: dueDay), weekday: weekday))
        case .yearly: return .yearly(month: dueDay.month, day: dueDay.day)
        case .custom: return nil
        }
    }

    /// The preset that produces exactly `rule` for `dueDay`, or `.custom`.
    /// The preset with this pattern. Mode and end don't count: "weekly, after completion, 5 times" is still Weekly.
    public static func matching(_ rule: RecurrenceRule, dueDay: LocalDay) -> RecurrencePreset {
        var pattern = rule
        pattern.mode = .fromSchedule
        pattern.end = .never
        return allCases.first { $0.rule(for: dueDay) == pattern } ?? .custom
    }

    /// Which occurrence of its weekday `day` is in its month: 1…4, or -1 for a 5th.
    public static func ordinal(of day: LocalDay) -> Int {
        let ordinal = (day.day - 1) / 7 + 1
        return ordinal > 4 ? -1 : ordinal
    }
}
