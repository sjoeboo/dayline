import Foundation
import Testing

@testable import DaylineRecurrence

struct RecurrenceFormatterTests {
    @Test(arguments: [
        (RecurrenceRule.daily, "Every day"),
        (RecurrenceRule(frequency: .daily, interval: 3), "Every 3 days"),
        (RecurrenceRule.everyWeekday, "Every weekday"),
        (RecurrenceRule.weekly(on: Set(Weekday.allCases)), "Every day"),
        (RecurrenceRule.weekly(on: [.thursday, .monday], every: 2), "Every 2 weeks on Mon, Thu"),
        (RecurrenceRule.everyWeekend, "Every weekend"),
        (RecurrenceRule.weekly(on: Weekday.weekend, every: 2), "Every 2 weeks on Sun, Sat"),
        (RecurrenceRule.weekly(on: Weekday.workdays, every: 2), "Every 2 weeks on Mon, Tue, Wed, Thu, Fri"),
        (RecurrenceRule.monthly(.ordinalWeekday(ordinal: -1, weekday: .friday)), "Monthly on the last Friday"),
        (
            RecurrenceRule.monthly(.ordinalWeekday(ordinal: 2, weekday: .tuesday), every: 2),
            "Every 2 months on the second Tuesday"
        ),
        (RecurrenceRule.monthly(.dayOfMonth(1)), "Monthly on the 1st"),
        (RecurrenceRule.monthly(.dayOfMonth(22)), "Monthly on the 22nd"),
        (RecurrenceRule.monthly(.dayOfMonth(13), every: 3), "Every 3 months on the 13th"),
        (RecurrenceRule.yearly(month: 12, day: 12), "Every year on Dec 12"),
        (RecurrenceRule.yearly(month: 2, day: 29, every: 4), "Every 4 years on Feb 29"),
        (RecurrenceRule(frequency: .monthly), "Monthly"),
        (RecurrenceRule(frequency: .weekly, interval: 2), "Every 2 weeks"),
    ])
    func summaries(_ rule: RecurrenceRule, _ expected: String) {
        #expect(RecurrenceFormatter.summary(for: rule, calendar: weekCalendar()) == expected)
    }

    @Test func weekdayOrderFollowsTheWeekStart() {
        // Saturday and Sunday straddle a Monday week start; "Every weekend" hides the order at interval 1.
        let rule = RecurrenceRule.weekly(on: [.saturday, .sunday, .monday])
        #expect(
            RecurrenceFormatter.summary(for: rule, calendar: weekCalendar(firstWeekday: 1)) == "Weekly on Sun, Mon, Sat"
        )
        #expect(
            RecurrenceFormatter.summary(for: rule, calendar: weekCalendar(firstWeekday: 2)) == "Weekly on Mon, Sat, Sun"
        )
    }

    @Test func anchorFillsMissingParts() {
        let summary = RecurrenceFormatter.summary(
            for: RecurrenceRule(frequency: .yearly), anchor: day("2026-12-12"), calendar: weekCalendar())
        #expect(summary == "Every year on Dec 12")
    }

    @Test(arguments: [
        (1, "1st"), (2, "2nd"), (3, "3rd"), (4, "4th"), (11, "11th"), (12, "12th"), (13, "13th"),
        (21, "21st"), (22, "22nd"), (23, "23rd"), (31, "31st"), (111, "111th"),
    ])
    func ordinalNumbers(_ number: Int, _ expected: String) {
        #expect(RecurrenceFormatter.ordinalNumber(number) == expected)
    }
}

struct RecurrencePresetTests {
    /// Expected summary for each preset given the due day.
    static func expectedSummary(_ preset: RecurrencePreset, _ due: LocalDay) -> String? {
        let weekday = Weekday(due)
        switch preset {
        case .daily: return "Every day"
        case .weekdays: return "Every weekday"
        case .weekends: return "Every weekend"
        case .weekly: return "Weekly on \(RecurrenceFormatter.shortName(weekday))"
        case .biweekly: return "Every 2 weeks on \(RecurrenceFormatter.shortName(weekday))"
        case .monthlyByDate: return "Monthly on the \(RecurrenceFormatter.ordinalNumber(due.day))"
        case .monthlyByWeekday:
            let ordinal = RecurrencePreset.ordinal(of: due)
            return "Monthly on the \(RecurrenceFormatter.ordinalWord(ordinal)) \(RecurrenceFormatter.fullName(weekday))"
        case .yearly:
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            return "Every year on \(months[due.month - 1]) \(due.day)"
        case .custom: return nil
        }
    }

    @Test(arguments: RecurrencePreset.allCases)
    func presetsRoundTripThroughMatchingAndFormatter(_ preset: RecurrencePreset) {
        for due in stride(from: 0, to: 400, by: 1).map({ day("2027-12-01").adding(days: $0) }) {
            guard let rule = preset.rule(for: due) else {
                #expect(preset == .custom)
                continue
            }
            #expect(RecurrencePreset.matching(rule, dueDay: due) == preset, "\(preset) on \(due)")
            #expect(
                RecurrenceFormatter.summary(for: rule, calendar: weekCalendar()) == Self.expectedSummary(preset, due),
                "\(preset) on \(due)")
            // The due day is itself an occurrence of the preset's rule.
            let previous = due.adding(days: -400)
            let reached = RecurrenceEngine.firstOccurrence(
                onOrAfter: due, startingFrom: due, rule: rule, calendar: weekCalendar())
            #expect(reached == due)
            #expect(RecurrenceEngine.nextOccurrence(after: previous, rule: rule, calendar: weekCalendar()) > previous)
        }
    }

    @Test func otherRulesAreCustom() {
        let due = day("2026-12-01")
        #expect(RecurrencePreset.matching(.weekly(on: [.monday]), dueDay: due) == .custom, "due is a Tuesday")
        #expect(RecurrencePreset.matching(RecurrenceRule(frequency: .daily, interval: 2), dueDay: due) == .custom)
        #expect(RecurrencePreset.matching(.weekly(on: [.tuesday]), dueDay: due) == .weekly)
        #expect(RecurrencePreset.custom.rule(for: due) == nil)
    }

    @Test(arguments: [("2026-12-01", 1), ("2026-12-08", 2), ("2026-12-22", 4), ("2026-12-29", -1), ("2026-12-31", -1)])
    func ordinalOfDay(_ raw: String, _ expected: Int) {
        #expect(RecurrencePreset.ordinal(of: day(raw)) == expected)
    }
}
