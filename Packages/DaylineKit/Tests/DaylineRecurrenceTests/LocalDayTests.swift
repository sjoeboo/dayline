import Foundation
import Testing

@testable import DaylineRecurrence

struct LocalDayTests {
    @Test(arguments: ["2026-12-01", "2024-02-29", "0001-01-01", "9999-12-31"])
    func parsesValidStrings(_ raw: String) throws {
        let day = try #require(LocalDay(raw))
        #expect(day.string == raw)
    }

    @Test(arguments: [
        "2026-13-01", "2026-02-29", "2026-04-31", "2026-1-01", "26-01-01", "2026/01/01", "2026-01-01T", "",
        "0000-01-01", "２０２６-01-01", "2026-0a-01",
    ])
    func rejectsInvalidStrings(_ raw: String) {
        #expect(LocalDay(raw) == nil)
    }

    @Test func leapYears() {
        #expect(LocalDay.isLeapYear(2024))
        #expect(LocalDay.isLeapYear(2000))
        #expect(!LocalDay.isLeapYear(1900))
        #expect(!LocalDay.isLeapYear(2026))
        #expect(LocalDay.daysInMonth(year: 2024, month: 2) == 29)
        #expect(LocalDay.daysInMonth(year: 2026, month: 2) == 28)
    }

    @Test func ordinalMatchesUnixEpoch() {
        #expect(LocalDay("1970-01-01")!.ordinal == 0)
        #expect(LocalDay("1969-12-31")!.ordinal == -1)
        #expect(LocalDay("2000-03-01")!.ordinal == 11_017)
    }

    @Test func ordinalRoundTripsAcrossCenturies() {
        for ordinal in stride(from: -719_162, through: 2_932_896, by: 997) {
            #expect(LocalDay(ordinal: ordinal).ordinal == ordinal)
        }
    }

    @Test(arguments: [
        ("1970-01-01", 5), ("2026-12-01", 3), ("2024-02-29", 5), ("2000-01-01", 7), ("1969-12-28", 1),
    ])
    func weekdayUsesCalendarNumbering(_ raw: String, _ weekday: Int) {
        #expect(LocalDay(raw)!.weekday == weekday)
    }

    @Test func addingDaysCrossesMonthsAndYears() {
        let day = LocalDay("2026-12-31")!
        #expect(day.adding(days: 1).string == "2027-01-01")
        #expect(LocalDay("2024-02-28")!.adding(days: 1).string == "2024-02-29")
        #expect(LocalDay("2026-03-01")!.adding(days: -1).string == "2026-02-28")
        #expect(day.days(until: LocalDay("2027-01-14")!) == 14)
    }

    @Test(arguments: [
        ("2026-01-31", 1, "2026-02-28"), ("2024-01-31", 1, "2024-02-29"), ("2026-12-15", 1, "2027-01-15"),
        ("2027-01-31", -2, "2026-11-30"), ("2026-03-31", 12, "2027-03-31"), ("2026-05-10", 0, "2026-05-10"),
    ])
    func addingMonthsClampsToMonthEnd(_ start: String, _ months: Int, _ expected: String) {
        #expect(LocalDay(start)!.adding(months: months).string == expected)
    }

    @Test func ordersChronologicallyLikeItsString() {
        let days = ["2026-01-09", "2025-12-31", "2026-01-10", "2026-10-01"].map { LocalDay($0)! }
        #expect(days.sorted().map(\.string) == days.map(\.string).sorted())
    }

    @Test func codableUsesTheStringForm() throws {
        let day = LocalDay("2026-07-04")!
        let data = try JSONEncoder().encode([day])
        #expect(String(decoding: data, as: UTF8.self) == #"["2026-07-04"]"#)
        #expect(try JSONDecoder().decode([LocalDay].self, from: data) == [day])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([LocalDay].self, from: Data(#"["x"]"#.utf8)) }
    }

    @Test func dateConversionUsesTheCalendarTimeZone() {
        let moment = instant("2026-12-01T03:00:00Z")
        #expect(LocalDay(moment, calendar: calendar("UTC")).string == "2026-12-01")
        #expect(LocalDay(moment, calendar: calendar("America/Los_Angeles")).string == "2026-11-30")
        #expect(LocalDay(moment, calendar: calendar("Asia/Tokyo")).string == "2026-12-01")
    }

    @Test func dateConversionIgnoresNonGregorianCalendars() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "UTC")!
        #expect(LocalDay(instant("2026-12-01T12:00:00Z"), calendar: buddhist).string == "2026-12-01")
    }

    /// Every day of 2026 survives LocalDay → start Date → LocalDay, including days whose midnight doesn't exist
    /// (America/Santiago and America/Havana move clocks at 00:00).
    @Test(arguments: ["America/New_York", "America/Santiago", "America/Havana", "Australia/Lord_Howe", "UTC"])
    func startOfDayRoundTripsThroughDSTTransitions(_ zone: String) {
        let calendar = calendar(zone)
        let first = LocalDay("2026-01-01")!
        for offset in 0..<365 {
            let day = first.adding(days: offset)
            let start = day.startDate(in: calendar)
            #expect(LocalDay(start, calendar: calendar) == day, "\(zone) \(day)")
            let justBefore = LocalDay(start.addingTimeInterval(-1), calendar: calendar)
            #expect(justBefore == day.adding(days: -1), "\(zone) \(day)")
        }
    }

    @Test func dateAtTimeHandlesTheSpringForwardGap() {
        let newYork = calendar("America/New_York")
        let day = LocalDay("2026-03-08")!
        #expect(day.date(at: TimeOfDay(hour: 9)!, in: newYork) == instant("2026-03-08T09:00:00-04:00"))
        // 02:30 doesn't exist that night; it resolves to an instant on the same day after the jump.
        let gap = day.date(at: TimeOfDay(hour: 2, minute: 30)!, in: newYork)
        #expect(LocalDay(gap, calendar: newYork) == day)
        #expect(gap >= instant("2026-03-08T03:00:00-04:00"))
    }
}

struct TimeOfDayTests {
    @Test func validatesRanges() {
        #expect(TimeOfDay(hour: 23, minute: 59)?.minutes == 1439)
        #expect(TimeOfDay(hour: 24) == nil)
        #expect(TimeOfDay(hour: 9, minute: 60) == nil)
        #expect(TimeOfDay(minutes: 1440) == nil)
        #expect(TimeOfDay(minutes: -1) == nil)
    }

    @Test func splitsIntoHourAndMinute() {
        let time = TimeOfDay(minutes: 570)!
        #expect(time.hour == 9)
        #expect(time.minute == 30)
        #expect(time.description == "09:30")
    }
}
