import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// The schedule picker's rules (PROJECT.md §5.3, §5.5). Tuesday 1 December 2026 is "today" throughout.
@MainActor
struct ScheduleDraftTests {
    let today = LocalDay("2026-12-01")!
    let cal: Calendar = {
        var calendar = calendar("America/New_York")
        calendar.firstWeekday = 1
        return calendar
    }()

    // MARK: Presets: create → store → read back → summary

    static let presetDays = ["2026-12-01", "2026-12-31", "2027-02-28", "2028-02-29", "2026-12-29", "2027-01-09"]

    @Test(arguments: RecurrencePreset.allCases.filter { $0 != .custom })
    func everyPresetRoundTripsThroughATask(_ preset: RecurrencePreset) throws {
        let f = try Fixture()
        for raw in Self.presetDays {
            let due = LocalDay(raw)!
            var draft = ScheduleDraft(dueDay: due)
            draft.applyPreset(preset, today: today, calendar: cal)
            let weekend = Weekday(due) == .saturday || Weekday(due) == .sunday
            if preset == .weekdays, weekend {
                #expect(draft.dueDay.map(Weekday.init) == .monday, "a weekend day snaps to the next weekday")
            } else if preset == .weekends, !weekend {
                #expect(draft.dueDay.map(Weekday.init) == .saturday, "a weekday snaps to the next Saturday")
            } else {
                #expect(draft.dueDay == due, "a preset built from the day keeps the day")
            }
            #expect(draft.preset(today: today) == preset)

            let task = try f.tasks.create(title: "\(preset) \(raw)")
            try f.tasks.applySchedule(draft, editedFrom: ScheduleDraft(task: task), to: [task])
            let reread = ScheduleDraft(task: task)
            #expect(reread == draft)
            #expect(reread.preset(today: today) == preset, "\(preset) on \(raw) is recognized again")
        }
    }

    @Test(arguments: [
        (RecurrencePreset.daily, "Every day"), (.weekdays, "Every weekday"), (.weekends, "Every weekend"),
        (.weekly, "Weekly on Tue"),
        (.biweekly, "Every 2 weeks on Tue"), (.monthlyByDate, "Monthly on the 1st"),
        (.monthlyByWeekday, "Monthly on the first Tuesday"), (.yearly, "Every year on Dec 1"),
    ])
    func presetSummaries(_ preset: RecurrencePreset, _ expected: String) throws {
        var draft = ScheduleDraft(dueDay: today)
        draft.applyPreset(preset, today: today, calendar: cal)
        let rule = try #require(draft.recurrence)
        #expect(RecurrenceFormatter.summary(for: rule, anchor: draft.dueDay, calendar: cal) == expected)
    }

    @Test func lastWeekdayOfTheMonthPreset() throws {
        var draft = ScheduleDraft(dueDay: LocalDay("2026-12-29")!)
        draft.applyPreset(.monthlyByWeekday, today: today, calendar: cal)
        let rule = try #require(draft.recurrence)
        #expect(RecurrenceFormatter.summary(for: rule, calendar: cal) == "Monthly on the last Tuesday")
        #expect(
            draft.upcomingOccurrences(calendar: cal).map(\.string) == ["2027-01-26", "2027-02-23", "2027-03-30"])
    }

    // MARK: Custom rules

    @Test(arguments: [
        (RecurrenceRule.weekly(on: [.monday, .thursday], every: 2), "Every 2 weeks on Mon, Thu", "2026-12-03"),
        (
            .monthly(.ordinalWeekday(ordinal: 2, weekday: .friday), every: 3), "Every 3 months on the second Friday",
            "2026-12-11"
        ),
        (.monthly(.dayOfMonth(15)), "Monthly on the 15th", "2026-12-15"),
        (RecurrenceRule(frequency: .daily, interval: 3), "Every 3 days", "2026-12-01"),
        (.yearly(month: 12, day: 1, every: 2), "Every 2 years on Dec 1", "2026-12-01"),
    ])
    func customRulesSnapTheDayAndReadBackAsCustom(_ rule: RecurrenceRule, _ summary: String, _ day: String) throws {
        let f = try Fixture()
        var draft = ScheduleDraft(dueDay: today)
        draft.setRecurrence(rule, today: today, calendar: cal)
        #expect(draft.dueDay?.string == day, "the series starts on its first occurrence on or after the day")
        let task = try f.tasks.create(title: "custom")
        try f.tasks.applySchedule(draft, editedFrom: ScheduleDraft(task: task), to: [task])
        let reread = ScheduleDraft(task: task)
        #expect(reread.recurrence == rule)
        #expect(RecurrenceFormatter.summary(for: reread.recurrence!, calendar: cal) == summary)
    }

    @Test func customEditorSwitchesUnitsKeepingWhatStillApplies() {
        let anchor = LocalDay("2026-12-01")!
        let weekly = RecurrenceRule.weekly(on: [.monday, .friday])
        #expect(
            weekly.with(frequency: .weekly, interval: 3, anchor: anchor) == .weekly(on: [.monday, .friday], every: 3))
        #expect(weekly.with(frequency: .monthly, interval: 1, anchor: anchor) == .monthly(.dayOfMonth(1)))
        #expect(weekly.with(frequency: .yearly, interval: 2, anchor: anchor) == .yearly(month: 12, day: 1, every: 2))
        #expect(RecurrenceRule.daily.with(frequency: .weekly, interval: 1, anchor: anchor) == .weekly(on: [.tuesday]))
        let byWeekday = RecurrenceRule.monthly(.ordinalWeekday(ordinal: -1, weekday: .friday))
        #expect(
            byWeekday.with(frequency: .monthly, interval: 2, anchor: anchor)
                == .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday), every: 2))
    }

    // MARK: Invariants

    @Test func noDateClearsTheWholeSchedule() {
        var draft = ScheduleDraft(
            dueDay: today, dueTime: TimeOfDay(hour: 9), durationMinutes: 30, recurrence: .daily,
            reminderOffsets: [15])
        draft.setDay(nil)
        #expect(draft == ScheduleDraft())
    }

    @Test func timeNeedsADayAndDurationNeedsATime() {
        var draft = ScheduleDraft()
        draft.setDuration(30)
        #expect(draft.durationMinutes == nil)
        draft.setTime(TimeOfDay(hour: 17), today: today)
        #expect(draft.dueDay == today)
        draft.setDuration(90)
        #expect(draft.durationMinutes == 90)
        draft.setDuration(100_000)
        #expect(draft.durationMinutes == 24 * 60)
        draft.setTime(nil, today: today)
        #expect(draft.durationMinutes == nil)
        #expect(draft.dueDay == today, "all-day keeps the day")
    }

    @Test func aRepeatWithNoDateStartsOnItsFirstDayFromToday() {
        var draft = ScheduleDraft()
        draft.setRecurrence(.weekly(on: [.friday]), today: today, calendar: cal)
        #expect(draft.dueDay?.string == "2026-12-04")
        var preset = ScheduleDraft()
        preset.applyPreset(.weekly, today: today, calendar: cal)
        #expect(preset.dueDay == today)
        #expect(preset.recurrence == .weekly(on: [.tuesday]))
    }

    @Test func presetRepeatsFollowTheDayButCustomOnesStay() {
        var draft = ScheduleDraft(dueDay: today)
        draft.applyPreset(.weekly, today: today, calendar: cal)
        draft.setDay(LocalDay("2026-12-03")!)
        #expect(draft.recurrence == .weekly(on: [.thursday]))
        #expect(draft.preset(today: today) == .weekly)

        draft.applyPreset(.monthlyByDate, today: today, calendar: cal)
        draft.setDay(LocalDay("2026-12-31")!)
        #expect(draft.recurrence == .monthly(.dayOfMonth(31)))

        let custom = RecurrenceRule.weekly(on: [.monday, .wednesday])
        draft.setRecurrence(custom, today: today, calendar: cal)
        draft.setDay(LocalDay("2027-01-08")!)
        #expect(draft.recurrence == custom)
    }

    @Test func remindersToggleSortedAndUnique() {
        var draft = ScheduleDraft()
        draft.toggleReminder(60, today: today)
        draft.toggleReminder(0, today: today)
        draft.toggleReminder(1440, today: today)
        #expect(draft.dueDay == today)
        #expect(draft.reminderOffsets == [0, 60, 1440])
        draft.toggleReminder(60, today: today)
        #expect(draft.reminderOffsets == [0, 1440])
        #expect(ScheduleDraft(dueDay: today, reminderOffsets: [30, 5, 30, -1]).reminderOffsets == [5, 30])
    }

    // MARK: Typed schedules

    var parserContext: ParserContext {
        ParserContext(now: instant("2026-12-01T10:00:00-05:00"), calendar: cal, weekStart: .sunday)
    }

    @Test func typedRepeatWithTime() throws {
        let result = try #require(ScheduleDraft().applying(text: "every other fri 3pm", context: parserContext))
        #expect(result.draft.dueDay?.string == "2026-12-04")
        #expect(result.draft.dueTime == TimeOfDay(hour: 15))
        #expect(result.draft.recurrence == .weekly(on: [.friday], every: 2))
        #expect(result.leftover.isEmpty)
    }

    @Test func typedTimeKeepsTheDayAndRepeat() throws {
        var draft = ScheduleDraft(dueDay: LocalDay("2026-12-10")!)
        draft.applyPreset(.weekly, today: today, calendar: cal)
        let result = try #require(draft.applying(text: "at 7:30pm for 45m", context: parserContext))
        #expect(result.draft.dueDay?.string == "2026-12-10")
        #expect(result.draft.dueTime == TimeOfDay(hour: 19, minute: 30))
        #expect(result.draft.durationMinutes == 45)
        #expect(result.draft.recurrence == .weekly(on: [.thursday]))
    }

    @Test func typedDayMovesAPresetRepeat() throws {
        var draft = ScheduleDraft(dueDay: today)
        draft.applyPreset(.weekly, today: today, calendar: cal)
        let result = try #require(draft.applying(text: "tomorrow", context: parserContext))
        #expect(result.draft.dueDay?.string == "2026-12-02")
        #expect(result.draft.recurrence == .weekly(on: [.wednesday]))
    }

    @Test func typedTimeWithNoDayUsesTheParsersDay() throws {
        let result = try #require(ScheduleDraft().applying(text: "9am", context: parserContext))
        #expect(result.draft.dueDay?.string == "2026-12-02", "9am has passed at 10:00, so tomorrow (D23)")
        #expect(result.draft.dueTime == TimeOfDay(hour: 9))
    }

    @Test func textWithoutAScheduleIsRejected() {
        #expect(ScheduleDraft().applying(text: "groceries", context: parserContext) == nil)
        #expect(ScheduleDraft().applying(text: "", context: parserContext) == nil)
        let partial = ScheduleDraft().applying(text: "tomorrow blah", context: parserContext)
        #expect(partial?.leftover == "blah")
    }

    // MARK: Committing to several tasks

    @Test func severalTasksTakeOnlyTheChangedParts() throws {
        let f = try Fixture()
        let first = try f.tasks.create(title: "a", dueDay: today, dueTime: TimeOfDay(hour: 9))
        let second = try f.tasks.create(title: "b", dueDay: LocalDay("2026-12-20")!)
        let third = try f.tasks.create(title: "c")
        let original = ScheduleDraft(task: first)
        var draft = original
        draft.setDuration(60)
        draft.toggleReminder(15, today: today)
        f.clock.advance()

        try f.tasks.applySchedule(draft, editedFrom: original, to: [first, second, third])

        #expect(first.durationMinutes == 60)
        #expect(first.reminderOffsets == [15])
        #expect(second.dueDay == "2026-12-20", "untouched day is kept")
        #expect(second.dueMinute == nil)
        #expect(second.durationMinutes == nil, "no time, so no duration")
        #expect(second.reminderOffsets == [15])
        #expect(third.dueDay == today.string, "a task with no day takes the draft's day for its reminder")
        #expect([first, second, third].allSatisfy { $0.updatedAt == f.clock.now })
    }

    @Test func unchangedTasksAreNotStamped() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "a", dueDay: today)
        let stamp = task.updatedAt
        f.clock.advance()
        let draft = ScheduleDraft(task: task)
        try f.tasks.applySchedule(draft, editedFrom: draft, to: [task])
        #expect(task.updatedAt == stamp)
    }

    @Test func noDateFromThePickerClearsEveryTask() throws {
        let f = try Fixture()
        let task = try f.tasks.create(
            title: "a", dueDay: today, dueTime: TimeOfDay(hour: 9), durationMinutes: 30, recurrence: .daily)
        let original = ScheduleDraft(task: task)
        var draft = original
        draft.setDay(nil)
        try f.tasks.applySchedule(draft, editedFrom: original, to: [task])
        #expect(task.dueDay == nil)
        #expect(task.dueMinute == nil)
        #expect(task.recurrence == nil)
    }
}

struct CalendarMonthTests {
    @Test func sixWeeksStartingOnTheWeekStart() {
        let december = CalendarMonth(containing: LocalDay("2026-12-15")!)
        let sunday = december.weeks(firstWeekday: 1)
        #expect(sunday.count == 6)
        #expect(sunday.allSatisfy { $0.count == 7 })
        #expect(sunday[0][0].string == "2026-11-29")
        #expect(sunday[5][6].string == "2027-01-09")
        let monday = december.weeks(firstWeekday: 2)
        #expect(monday[0][0].string == "2026-11-30")
        #expect(monday[0][1].string == "2026-12-01")
    }

    @Test func aMonthStartingOnTheWeekStartBeginsInItsFirstCell() {
        // February 2026 starts on a Sunday.
        #expect(CalendarMonth(containing: LocalDay("2026-02-10")!).weeks(firstWeekday: 1)[0][0].string == "2026-02-01")
    }

    @Test func pagingAndColumns() {
        let january = CalendarMonth(containing: LocalDay("2027-01-31")!)
        #expect(january.adding(months: -1) == CalendarMonth(containing: LocalDay("2026-12-01")!))
        #expect(january.adding(months: 13).firstDay.string == "2028-02-01")
        #expect(january.contains(LocalDay("2027-01-01")!))
        #expect(!january.contains(LocalDay("2026-01-01")!))
        #expect(CalendarMonth.weekdayColumns(firstWeekday: 2).first == .monday)
        #expect(CalendarMonth.weekdayColumns(firstWeekday: 2).last == .sunday)
        #expect(
            CalendarMonth.weekdayColumns(firstWeekday: 7) == [
                .saturday, .sunday, .monday, .tuesday,
                .wednesday, .thursday, .friday,
            ])
    }
}
