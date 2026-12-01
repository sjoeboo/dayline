import Foundation

@testable import DaylineRecurrence

/// Parses an ISO 8601 timestamp with an explicit offset, so test instants never depend on the host's zone.
func instant(_ iso: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    guard let date = formatter.date(from: iso) else { fatalError("Bad timestamp \(iso)") }
    return date
}

func calendar(_ identifier: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: identifier)!
    return calendar
}

func day(_ raw: String) -> LocalDay {
    guard let day = LocalDay(raw) else { fatalError("Bad day \(raw)") }
    return day
}

/// A Gregorian calendar in New York whose weeks start on `firstWeekday` (1 = Sunday, 2 = Monday).
func weekCalendar(firstWeekday: Int = 1) -> Calendar {
    var calendar = calendar("America/New_York")
    calendar.firstWeekday = firstWeekday
    return calendar
}
