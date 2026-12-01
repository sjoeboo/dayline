import Foundation
import Testing

@testable import DaylineRecurrence

struct RecurrenceEngineTests {
    struct NextCase: Sendable, CustomTestStringConvertible {
        let name: String
        let rule: RecurrenceRule
        let after: String
        let expected: String
        var firstWeekday = 1
        var testDescription: String { "\(name): after \(after) → \(expected)" }
    }

    static let mon: Set<Weekday> = [.monday]
    static let monThu: Set<Weekday> = [.monday, .thursday]
    static let sunMon: Set<Weekday> = [.sunday, .monday]

    @Test(arguments: [
        // Daily
        NextCase(name: "daily", rule: .daily, after: "2026-12-01", expected: "2026-12-02"),
        NextCase(name: "daily year boundary", rule: .daily, after: "2026-12-31", expected: "2027-01-01"),
        NextCase(
            name: "every 3 days, non-leap Feb", rule: RecurrenceRule(frequency: .daily, interval: 3),
            after: "2026-02-27", expected: "2026-03-02"),
        NextCase(
            name: "every 3 days, leap Feb", rule: RecurrenceRule(frequency: .daily, interval: 3),
            after: "2028-02-27", expected: "2028-03-01"),
        NextCase(name: "daily into DST start", rule: .daily, after: "2026-03-07", expected: "2026-03-08"),
        NextCase(
            name: "every 7 days across DST end", rule: RecurrenceRule(frequency: .daily, interval: 7),
            after: "2026-10-29", expected: "2026-11-05"),
        NextCase(
            name: "every 365 days hits Feb 29", rule: RecurrenceRule(frequency: .daily, interval: 365),
            after: "2027-03-01", expected: "2028-02-29"),

        // Weekly
        NextCase(name: "weekly Mon from Tue", rule: .weekly(on: mon), after: "2026-12-01", expected: "2026-12-07"),
        NextCase(name: "weekly Mon from Mon", rule: .weekly(on: mon), after: "2026-12-07", expected: "2026-12-14"),
        NextCase(name: "Mon/Thu from Mon", rule: .weekly(on: monThu), after: "2026-12-07", expected: "2026-12-10"),
        NextCase(name: "Mon/Thu from Thu", rule: .weekly(on: monThu), after: "2026-12-10", expected: "2026-12-14"),
        NextCase(name: "weekdays from Fri", rule: .everyWeekday, after: "2026-12-04", expected: "2026-12-07"),
        NextCase(name: "weekdays from Sat", rule: .everyWeekday, after: "2026-12-05", expected: "2026-12-07"),
        NextCase(name: "weekdays over New Year", rule: .everyWeekday, after: "2026-12-31", expected: "2027-01-01"),
        NextCase(name: "weekdays first Monday", rule: .everyWeekday, after: "2027-01-01", expected: "2027-01-04"),
        NextCase(
            name: "biweekly Mon/Thu same week", rule: .weekly(on: monThu, every: 2), after: "2026-12-07",
            expected: "2026-12-10"),
        NextCase(
            name: "biweekly Mon/Thu skips a week", rule: .weekly(on: monThu, every: 2), after: "2026-12-10",
            expected: "2026-12-21"),
        NextCase(
            name: "biweekly anchored mid-week", rule: .weekly(on: monThu, every: 2), after: "2026-12-08",
            expected: "2026-12-10"),
        NextCase(
            name: "every 3 weeks Fri", rule: .weekly(on: [.friday], every: 3), after: "2026-12-04",
            expected: "2026-12-25"),
        NextCase(
            name: "biweekly Sun/Mon, Sunday-start week", rule: .weekly(on: sunMon, every: 2), after: "2026-12-06",
            expected: "2026-12-07", firstWeekday: 1),
        NextCase(
            name: "biweekly Sun/Mon, Monday-start week", rule: .weekly(on: sunMon, every: 2), after: "2026-12-06",
            expected: "2026-12-14", firstWeekday: 2),
        NextCase(
            name: "biweekly Sun/Mon from Mon, Monday-start", rule: .weekly(on: sunMon, every: 2),
            after: "2026-12-07", expected: "2026-12-13", firstWeekday: 2),
        NextCase(
            name: "biweekly Sun/Mon from Mon, Sunday-start", rule: .weekly(on: sunMon, every: 2),
            after: "2026-12-07", expected: "2026-12-20", firstWeekday: 1),
        NextCase(
            name: "weekly Tue across DST start", rule: .weekly(on: [.tuesday]), after: "2026-03-03",
            expected: "2026-03-10"),
        NextCase(
            name: "weekly Sun onto DST end", rule: .weekly(on: [.sunday]), after: "2026-10-25",
            expected: "2026-11-01"),
        NextCase(
            name: "biweekly Wed over New Year", rule: .weekly(on: [.wednesday], every: 2), after: "2026-12-23",
            expected: "2027-01-06"),
        NextCase(
            name: "weekly without days uses due weekday", rule: RecurrenceRule(frequency: .weekly),
            after: "2026-12-01", expected: "2026-12-08"),
        NextCase(
            name: "weekly every day", rule: .weekly(on: Set(Weekday.allCases)), after: "2026-12-05",
            expected: "2026-12-06"),

        // Monthly
        NextCase(
            name: "monthly 1st over New Year", rule: .monthly(.dayOfMonth(1)), after: "2026-12-01",
            expected: "2027-01-01"),
        NextCase(
            name: "monthly 15th same month", rule: .monthly(.dayOfMonth(15)), after: "2026-12-01",
            expected: "2026-12-15"),
        NextCase(
            name: "31st clamps in Feb", rule: .monthly(.dayOfMonth(31)), after: "2026-01-31", expected: "2026-02-28"),
        NextCase(
            name: "31st recovers in Mar", rule: .monthly(.dayOfMonth(31)), after: "2026-02-28",
            expected: "2026-03-31"),
        NextCase(
            name: "31st clamps in Apr", rule: .monthly(.dayOfMonth(31)), after: "2026-04-15", expected: "2026-04-30"),
        NextCase(
            name: "30th in leap Feb", rule: .monthly(.dayOfMonth(30)), after: "2028-01-30", expected: "2028-02-29"),
        NextCase(
            name: "29th in non-leap Feb", rule: .monthly(.dayOfMonth(29)), after: "2026-01-29",
            expected: "2026-02-28"),
        NextCase(
            name: "every 2 months on the 31st", rule: .monthly(.dayOfMonth(31), every: 2), after: "2026-12-31",
            expected: "2027-02-28"),
        NextCase(
            name: "quarterly on the 15th", rule: .monthly(.dayOfMonth(15), every: 3), after: "2026-11-15",
            expected: "2027-02-15"),
        NextCase(
            name: "every 6 months", rule: .monthly(.dayOfMonth(10), every: 6), after: "2026-12-10",
            expected: "2027-06-10"),
        NextCase(
            name: "last Friday", rule: .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday)),
            after: "2026-12-01", expected: "2026-12-25"),
        NextCase(
            name: "last Friday next month", rule: .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday)),
            after: "2026-12-25", expected: "2027-01-29"),
        NextCase(
            name: "2nd Tuesday", rule: .monthly(.ordinalWeekday(ordinal: 2, weekday: .tuesday)),
            after: "2026-12-01", expected: "2026-12-08"),
        NextCase(
            name: "2nd Tuesday next month", rule: .monthly(.ordinalWeekday(ordinal: 2, weekday: .tuesday)),
            after: "2026-12-08", expected: "2027-01-12"),
        NextCase(
            name: "1st Monday", rule: .monthly(.ordinalWeekday(ordinal: 1, weekday: .monday)), after: "2026-02-01",
            expected: "2026-02-02"),
        NextCase(
            name: "4th Thursday", rule: .monthly(.ordinalWeekday(ordinal: 4, weekday: .thursday)),
            after: "2026-11-01", expected: "2026-11-26"),
        NextCase(
            name: "every 2 months, last Sunday",
            rule: .monthly(.ordinalWeekday(ordinal: -1, weekday: .sunday), every: 2), after: "2026-03-29",
            expected: "2026-05-31"),
        NextCase(
            name: "1st Sunday is DST end", rule: .monthly(.ordinalWeekday(ordinal: 1, weekday: .sunday)),
            after: "2026-10-31", expected: "2026-11-01"),
        NextCase(
            name: "last Monday of Feb", rule: .monthly(.ordinalWeekday(ordinal: -1, weekday: .monday)),
            after: "2026-02-01", expected: "2026-02-23"),
        NextCase(
            name: "monthly without pattern uses due day", rule: RecurrenceRule(frequency: .monthly),
            after: "2026-03-14", expected: "2026-04-14"),

        // Yearly
        NextCase(
            name: "Dec 12 later this year", rule: .yearly(month: 12, day: 12), after: "2026-12-01",
            expected: "2026-12-12"),
        NextCase(
            name: "Dec 12 next year", rule: .yearly(month: 12, day: 12), after: "2026-12-12",
            expected: "2027-12-12"),
        NextCase(
            name: "Feb 29 → Feb 28", rule: .yearly(month: 2, day: 29), after: "2024-02-29",
            expected: "2025-02-28"),
        NextCase(
            name: "Feb 29 stays clamped", rule: .yearly(month: 2, day: 29), after: "2025-02-28",
            expected: "2026-02-28"),
        NextCase(
            name: "Feb 29 returns in leap year", rule: .yearly(month: 2, day: 29), after: "2027-03-01",
            expected: "2028-02-29"),
        NextCase(
            name: "every 4 years on Feb 29", rule: .yearly(month: 2, day: 29, every: 4), after: "2024-02-29",
            expected: "2028-02-29"),
        NextCase(
            name: "Jan 1 over New Year", rule: .yearly(month: 1, day: 1), after: "2026-12-31",
            expected: "2027-01-01"),
        NextCase(
            name: "every 2 years", rule: .yearly(month: 12, day: 12, every: 2), after: "2026-12-12",
            expected: "2028-12-12"),
        NextCase(
            name: "yearly on a DST day", rule: .yearly(month: 3, day: 8), after: "2026-03-08",
            expected: "2027-03-08"),
        NextCase(
            name: "yearly without date uses due day", rule: RecurrenceRule(frequency: .yearly),
            after: "2026-07-04", expected: "2027-07-04"),
        NextCase(
            name: "every 3 years, date passed", rule: .yearly(month: 1, day: 31, every: 3), after: "2026-02-01",
            expected: "2029-01-31"),
    ])
    func nextOccurrence(_ testCase: NextCase) {
        let next = RecurrenceEngine.nextOccurrence(
            after: day(testCase.after), rule: testCase.rule, calendar: weekCalendar(firstWeekday: testCase.firstWeekday)
        )
        #expect(next.string == testCase.expected)
    }

    struct AdvanceCase: Sendable, CustomTestStringConvertible {
        let name: String
        let rule: RecurrenceRule
        let due: String?
        let today: String
        let expected: String
        var testDescription: String { "\(name): due \(due ?? "–") today \(today) → \(expected)" }
    }

    @Test(arguments: [
        AdvanceCase(
            name: "overdue daily lands today", rule: .daily, due: "2026-11-25", today: "2026-12-01",
            expected: "2026-12-01"),
        AdvanceCase(
            name: "overdue every 3 days on rhythm", rule: RecurrenceRule(frequency: .daily, interval: 3),
            due: "2026-11-25", today: "2026-12-01", expected: "2026-12-01"),
        AdvanceCase(
            name: "overdue every 3 days off rhythm", rule: RecurrenceRule(frequency: .daily, interval: 3),
            due: "2026-11-25", today: "2026-12-02", expected: "2026-12-04"),
        AdvanceCase(
            name: "overdue biweekly keeps week parity", rule: .weekly(on: [.monday, .thursday], every: 2),
            due: "2026-11-09", today: "2026-12-01", expected: "2026-12-07"),
        AdvanceCase(
            name: "upcoming weekday", rule: .everyWeekday, due: "2026-12-03", today: "2026-12-01",
            expected: "2026-12-04"),
        AdvanceCase(name: "due today", rule: .daily, due: "2026-12-01", today: "2026-12-01", expected: "2026-12-02"),
        AdvanceCase(
            name: "no due day starts from today", rule: .weekly(on: [.monday]), due: nil, today: "2026-12-01",
            expected: "2026-12-07"),
        AdvanceCase(
            name: "overdue 31st clamps", rule: .monthly(.dayOfMonth(31)), due: "2026-01-31",
            today: "2026-04-10", expected: "2026-04-30"),
        AdvanceCase(
            name: "overdue yearly", rule: .yearly(month: 12, day: 12), due: "2024-12-12", today: "2026-12-01",
            expected: "2026-12-12"),
        AdvanceCase(
            name: "overdue yearly falls on today", rule: .yearly(month: 12, day: 1), due: "2025-12-01",
            today: "2026-12-01", expected: "2026-12-01"),
        AdvanceCase(
            name: "years overdue daily", rule: .daily, due: "2020-01-01", today: "2026-12-01",
            expected: "2026-12-01"),
        AdvanceCase(
            name: "overdue weekday skips weekend", rule: .everyWeekday, due: "2026-11-27",
            today: "2026-11-28", expected: "2026-11-30"),
    ])
    func advance(_ testCase: AdvanceCase) {
        let next = RecurrenceEngine.advance(
            dueDay: testCase.due.map(day), rule: testCase.rule, today: day(testCase.today), calendar: weekCalendar())
        #expect(next.string == testCase.expected)
    }

    // MARK: - Properties

    static let sampleRules: [RecurrenceRule] = [
        .daily, RecurrenceRule(frequency: .daily, interval: 5), .everyWeekday, .weekly(on: [.saturday]),
        .weekly(on: [.monday, .thursday], every: 2), .weekly(on: [.sunday, .monday], every: 3),
        .monthly(.dayOfMonth(31)), .monthly(.dayOfMonth(1), every: 4),
        .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday)),
        .monthly(.ordinalWeekday(ordinal: 3, weekday: .wednesday), every: 2), .yearly(month: 2, day: 29),
        .yearly(month: 10, day: 31, every: 2),
    ]

    /// Every third day across 2026–2028, both week starts.
    static var sampleDays: [LocalDay] {
        stride(from: 0, to: 3 * 366, by: 3).map { day("2026-01-01").adding(days: $0) }
    }

    @Test(arguments: sampleRules)
    func nextIsAlwaysLaterAndMatchesTheRule(_ rule: RecurrenceRule) {
        for firstWeekday in [1, 2] {
            let calendar = weekCalendar(firstWeekday: firstWeekday)
            for start in Self.sampleDays {
                let next = RecurrenceEngine.nextOccurrence(after: start, rule: rule, calendar: calendar)
                #expect(next > start, "\(rule) after \(start)")
                #expect(Self.matches(next, rule.resolved(anchor: start)), "\(rule) after \(start) gave \(next)")
            }
        }
    }

    @Test(arguments: sampleRules)
    func firstOccurrenceIsOnOrAfterTargetAndOnTheChain(_ rule: RecurrenceRule) {
        let calendar = weekCalendar()
        let anchor = day("2026-01-05")
        for target in Self.sampleDays.prefix(120) {
            let first = RecurrenceEngine.firstOccurrence(
                onOrAfter: target, startingFrom: anchor, rule: rule, calendar: calendar)
            #expect(first >= target)
            // Walking the chain by hand reaches the same day.
            var walked = anchor
            while walked < target {
                walked = RecurrenceEngine.nextOccurrence(after: walked, rule: rule, calendar: calendar)
            }
            #expect(first == walked, "\(rule) target \(target)")
        }
    }

    @Test func advanceNeverReturnsAPastOrCurrentDueDay() {
        let calendar = weekCalendar()
        let today = day("2027-06-15")
        for rule in Self.sampleRules {
            for due in Self.sampleDays {
                let next = RecurrenceEngine.advance(dueDay: due, rule: rule, today: today, calendar: calendar)
                #expect(next > due)
                #expect(next >= today)
            }
        }
    }

    @Test func occurrencesPreviewTheNextDaysAfterTheAnchor() {
        let calendar = weekCalendar()
        #expect(
            RecurrenceEngine.occurrences(
                after: day("2026-12-01"), rule: .weekly(on: [.tuesday, .thursday]), count: 3, calendar: calendar)
                == [day("2026-12-03"), day("2026-12-08"), day("2026-12-10")])
        #expect(
            RecurrenceEngine.occurrences(
                after: day("2027-01-31"), rule: .monthly(.dayOfMonth(31)), count: 3, calendar: calendar)
                == [day("2027-02-28"), day("2027-03-31"), day("2027-04-30")])
        #expect(
            RecurrenceEngine.occurrences(after: day("2026-12-01"), rule: .daily, count: 0, calendar: calendar).isEmpty)
    }

    /// Whether `day` is a valid occurrence day for a resolved rule (ignoring interval phase).
    static func matches(_ day: LocalDay, _ rule: RecurrenceRule) -> Bool {
        switch rule.frequency {
        case .daily:
            return true
        case .weekly:
            return rule.weekdays!.contains(Weekday(day))
        case .monthly:
            return RecurrenceEngine.occurrence(of: rule.monthly!, year: day.year, month: day.month) == day
        case .yearly:
            let date = rule.yearly!
            return day.month == date.month
                && day.day == min(date.day, LocalDay.daysInMonth(year: day.year, month: date.month))
        }
    }
}
