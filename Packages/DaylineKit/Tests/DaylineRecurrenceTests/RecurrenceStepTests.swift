import Foundation
import Testing

@testable import DaylineRecurrence

/// Completing a repeating task: mode (`every` / `every!`) and end conditions (D35).
struct RecurrenceStepTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let dec1 = LocalDay(year: 2026, month: 12, day: 1)!

    func next(_ step: RecurrenceEngine.Step) -> LocalDay? {
        if case .next(let day, _) = step { return day }
        return nil
    }

    @Test func fromScheduleMatchesAdvance() {
        let rule = RecurrenceRule.weekly(on: [.monday, .thursday])
        let step = RecurrenceEngine.step(dueDay: dec1, rule: rule, today: dec1, calendar: calendar)
        #expect(step == .next(day: LocalDay(year: 2026, month: 12, day: 3)!, rule: rule))
    }

    @Test func fromCompletionCountsFromTheCompletionDay() {
        var rule = RecurrenceRule(frequency: .daily, interval: 3)
        rule.mode = .fromCompletion
        // Due a week ago, done today: next is 3 days from today, not from the old due day.
        let step = RecurrenceEngine.step(dueDay: dec1.adding(days: -7), rule: rule, today: dec1, calendar: calendar)
        #expect(next(step) == dec1.adding(days: 3))
    }

    @Test(arguments: [
        (RecurrenceRule.Frequency.daily, 2, "2026-12-03"), (.weekly, 1, "2026-12-08"), (.monthly, 1, "2027-01-01"),
        (.yearly, 1, "2027-12-01"),
    ])
    func afterCompletionUnits(frequency: RecurrenceRule.Frequency, interval: Int, expected: String) {
        let rule = RecurrenceRule(frequency: frequency, interval: interval)
        #expect(RecurrenceEngine.afterCompletion(dec1, rule: rule) == LocalDay(expected))
    }

    @Test func afterCompletionClampsMonthEnds() {
        let jan31 = LocalDay(year: 2027, month: 1, day: 31)!
        let rule = RecurrenceRule(frequency: .monthly)
        #expect(RecurrenceEngine.afterCompletion(jan31, rule: rule) == LocalDay(year: 2027, month: 2, day: 28))
    }

    @Test func untilEndsWhenTheNextDayIsPastIt() {
        var rule = RecurrenceRule.daily
        rule.end = .until(LocalDay(year: 2026, month: 12, day: 2)!)
        #expect(next(RecurrenceEngine.step(dueDay: dec1, rule: rule, today: dec1, calendar: calendar)) != nil)
        let dec2 = dec1.adding(days: 1)
        #expect(RecurrenceEngine.step(dueDay: dec2, rule: rule, today: dec2, calendar: calendar) == .ended)
    }

    @Test func countCountsDownAndEndsOnTheLast() {
        var rule = RecurrenceRule.daily
        rule.end = .count(2)
        guard
            case .next(_, let after) = RecurrenceEngine.step(dueDay: dec1, rule: rule, today: dec1, calendar: calendar)
        else {
            Issue.record("expected a next occurrence")
            return
        }
        #expect(after.end == .count(1))
        #expect(RecurrenceEngine.step(dueDay: dec1, rule: after, today: dec1, calendar: calendar) == .ended)
    }

    @Test func summaries() {
        var every3 = RecurrenceRule(frequency: .daily, interval: 3)
        every3.mode = .fromCompletion
        #expect(RecurrenceFormatter.summary(for: every3, calendar: calendar) == "Every 3 days after completion")
        var until = RecurrenceRule.everyWeekday
        until.end = .until(LocalDay(year: 2027, month: 3, day: 1)!)
        #expect(RecurrenceFormatter.summary(for: until, calendar: calendar) == "Every weekday, until Mar 1, 2027")
        var count = RecurrenceRule.daily
        count.end = .count(1)
        #expect(RecurrenceFormatter.summary(for: count, calendar: calendar) == "Every day, 1 more time")
    }
}
