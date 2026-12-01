import DaylineRecurrence
import Foundation

@testable import DaylineParsing

/// Tuesday 1 December 2026, 10:00 in New York.
let baseNow = "2026-12-01T10:00:00-05:00"
/// Wednesday 30 December 2026, 10:00: near the year boundary.
let yearEndNow = "2026-12-30T10:00:00-05:00"
/// Saturday 7 March 2026, 22:00: the evening before US DST starts.
let dstEveNow = "2026-03-07T22:00:00-05:00"
/// Sunday 8 March 2026, 01:30 EST: before the 04:00 rollover, so the logical day is still 7 March.
let dstNightNow = "2026-03-08T01:30:00-05:00"

func instant(_ iso: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: iso)!
}

func context(_ now: String = baseNow, locale: String = "en_US", weekStart: Weekday = .sunday) -> ParserContext {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return ParserContext(
        now: instant(now), calendar: calendar, weekStart: weekStart, locale: Locale(identifier: locale))
}

func minutes(_ clock: String) -> Int {
    let parts = clock.split(separator: ":").map { Int($0)! }
    return parts[0] * 60 + parts[1]
}
