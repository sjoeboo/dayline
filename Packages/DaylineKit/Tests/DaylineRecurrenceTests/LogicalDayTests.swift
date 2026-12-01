import Foundation
import Testing

@testable import DaylineRecurrence

struct LogicalDayTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let now: String
        let dayEndsAtHour: Int
        let expected: String
        var testDescription: String { "\(now) ends@\(dayEndsAtHour) → \(expected)" }
    }

    /// New York, 2026: DST starts Sunday 8 March (02:00 → 03:00) and ends Sunday 1 November (02:00 → 01:00).
    @Test(arguments: [
        Case(now: "2026-03-07T23:59:00-05:00", dayEndsAtHour: 4, expected: "2026-03-07"),
        Case(now: "2026-03-08T00:30:00-05:00", dayEndsAtHour: 4, expected: "2026-03-07"),
        Case(now: "2026-03-08T01:30:00-05:00", dayEndsAtHour: 4, expected: "2026-03-07"),
        Case(now: "2026-03-08T03:30:00-04:00", dayEndsAtHour: 4, expected: "2026-03-07"),
        Case(now: "2026-03-08T04:00:00-04:00", dayEndsAtHour: 4, expected: "2026-03-08"),
        // Subtracting a fixed 4 h would land on 23:30 the previous evening (EST) and get this wrong.
        Case(now: "2026-03-08T04:30:00-04:00", dayEndsAtHour: 4, expected: "2026-03-08"),
        Case(now: "2026-11-01T01:30:00-04:00", dayEndsAtHour: 4, expected: "2026-10-31"),
        Case(now: "2026-11-01T01:30:00-05:00", dayEndsAtHour: 4, expected: "2026-10-31"),
        Case(now: "2026-11-01T03:59:00-05:00", dayEndsAtHour: 4, expected: "2026-10-31"),
        Case(now: "2026-11-01T04:00:00-05:00", dayEndsAtHour: 4, expected: "2026-11-01"),
        Case(now: "2026-03-08T00:30:00-05:00", dayEndsAtHour: 0, expected: "2026-03-08"),
        Case(now: "2026-01-01T02:00:00-05:00", dayEndsAtHour: 4, expected: "2025-12-31"),
        Case(now: "2026-06-15T05:00:00-04:00", dayEndsAtHour: 6, expected: "2026-06-14"),
        Case(now: "2026-06-15T05:00:00-04:00", dayEndsAtHour: -3, expected: "2026-06-15"),
        Case(now: "2026-06-15T23:30:00-04:00", dayEndsAtHour: 99, expected: "2026-06-15"),
    ])
    func rolloverHourInNewYork(_ testCase: Case) {
        let today = LogicalDay.today(
            now: instant(testCase.now), calendar: calendar("America/New_York"), dayEndsAtHour: testCase.dayEndsAtHour)
        #expect(today.string == testCase.expected)
    }

    @Test func defaultsToFourAM() {
        let newYork = calendar("America/New_York")
        #expect(LogicalDay.today(now: instant("2026-12-02T03:59:00-05:00"), calendar: newYork).string == "2026-12-01")
        #expect(LogicalDay.today(now: instant("2026-12-02T04:00:00-05:00"), calendar: newYork).string == "2026-12-02")
    }

    @Test func overdueIsStrictlyBeforeToday() {
        let today = LocalDay("2026-12-01")!
        #expect(LogicalDay.isOverdue(LocalDay("2026-11-30")!, today: today))
        #expect(!LogicalDay.isOverdue(today, today: today))
        #expect(!LogicalDay.isOverdue(LocalDay("2026-12-02")!, today: today))
    }
}
