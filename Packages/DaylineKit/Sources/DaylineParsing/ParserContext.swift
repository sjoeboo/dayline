import DaylineRecurrence
import Foundation

/// Everything the parser needs from the outside world. Nothing in the parser reads the clock or the device
/// settings; the app builds this from `Date()`, `Calendar.current`, `Locale.current` and user preferences.
public struct ParserContext: Sendable {
    public var now: Date
    /// Calendar used to place `now`; its time zone is replaced by `timeZone` and its first weekday by `weekStart`.
    public var calendar: Calendar
    public var timeZone: TimeZone
    public var weekStart: Weekday
    /// Decides whether `12/1` means December 1 (M/D) or 12 January (D/M).
    public var locale: Locale
    /// The logical day ends at this hour (PROJECT.md D11), so "today" at 01:30 is still yesterday's date.
    public var dayEndsAtHour: Int
    /// Default times, minutes after midnight.
    public var tonightMinute: Int
    public var morningMinute: Int
    public var afternoonMinute: Int
    public var eveningMinute: Int
    /// Existing list names. A `#` followed by one of them, spaces included ("#🏠 Home", "#Side Projects"), is that list.
    public var knownListNames: [String]

    public init(
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone? = nil,
        weekStart: Weekday? = nil,
        locale: Locale = Locale(identifier: "en_US"),
        dayEndsAtHour: Int = LogicalDay.defaultDayEndsAtHour,
        tonightMinute: Int = 19 * 60,
        morningMinute: Int = 9 * 60,
        afternoonMinute: Int = 15 * 60,
        eveningMinute: Int = 19 * 60,
        knownListNames: [String] = []
    ) {
        self.now = now
        self.calendar = calendar
        self.timeZone = timeZone ?? calendar.timeZone
        self.weekStart = weekStart ?? Weekday(rawValue: calendar.firstWeekday) ?? .sunday
        self.locale = locale
        self.dayEndsAtHour = dayEndsAtHour
        self.tonightMinute = tonightMinute
        self.morningMinute = morningMinute
        self.afternoonMinute = afternoonMinute
        self.eveningMinute = eveningMinute
        self.knownListNames = knownListNames
    }

    /// `calendar` with `timeZone` and `weekStart` applied.
    var effectiveCalendar: Calendar {
        var calendar = calendar
        calendar.timeZone = timeZone
        calendar.firstWeekday = weekStart.rawValue
        return calendar
    }

    /// Whether the locale writes numeric dates month-first (`12/1` = Dec 1).
    var monthFirst: Bool {
        let pattern = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "M/d"
        guard let month = pattern.firstIndex(of: "M"), let day = pattern.firstIndex(of: "d") else { return true }
        return month < day
    }
}
