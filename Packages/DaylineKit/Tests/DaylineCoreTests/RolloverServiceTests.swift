import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// End-of-day rollover (PROJECT.md §5.6, D11). New York time.
@MainActor
struct RolloverServiceTests {
    let ny = calendar("America/New_York")
    var settings = DaylineSettings()

    func service(_ f: Fixture) -> RolloverService { RolloverService(context: f.context, now: { f.clock.now }) }

    func pending(_ f: Fixture, at iso: String, lastCheck: String? = nil, settings: DaylineSettings? = nil) throws
        -> [String]
    {
        try service(f).pendingRollover(
            now: instant(iso), calendar: ny, settings: settings ?? self.settings,
            lastCheckDay: lastCheck.flatMap(LocalDay.init)
        ).map(\.title)
    }

    @Test func theDayEndsAtFourNotMidnight() throws {
        let f = try Fixture()
        try f.tasks.create(title: "Monday task", dueDay: LocalDay("2026-11-30")!)
        // 03:59 Tuesday is still Monday: nothing overdue yet.
        #expect(try pending(f, at: "2026-12-01T03:59:00-05:00").isEmpty)
        #expect(try pending(f, at: "2026-12-01T04:00:00-05:00") == ["Monday task"])
        var late = settings
        late.dayEndsAtHour = 6
        #expect(try pending(f, at: "2026-12-01T05:00:00-05:00", settings: late).isEmpty)
    }

    @Test func dstNightUsesTheWallClockHour() throws {
        let f = try Fixture()
        try f.tasks.create(title: "Saturday", dueDay: LocalDay("2026-03-07")!)
        // Clocks jump 02:00 → 03:00 on Sunday 8 March. 03:30 EDT is still Saturday's logical day.
        #expect(try pending(f, at: "2026-03-08T03:30:00-04:00").isEmpty)
        #expect(try pending(f, at: "2026-03-08T04:00:00-04:00") == ["Saturday"])
    }

    @Test func aWeekAwayOffersEverythingOverdueOldestFirst() throws {
        let f = try Fixture()
        try f.tasks.create(title: "week ago", dueDay: LocalDay("2026-11-24")!)
        try f.tasks.create(title: "yesterday", dueDay: LocalDay("2026-11-30")!)
        try f.tasks.create(title: "today", dueDay: LocalDay("2026-12-01")!)
        try f.tasks.create(title: "undated")
        let done = try f.tasks.create(title: "done", dueDay: LocalDay("2026-11-20")!)
        try f.tasks.complete(done)
        #expect(
            try pending(f, at: "2026-12-01T09:00:00-05:00", lastCheck: "2026-11-24") == ["week ago", "yesterday"])
    }

    @Test func notNowWaitsForTheNextLogicalDay() throws {
        let f = try Fixture()
        try f.tasks.create(title: "late", dueDay: LocalDay("2026-11-30")!)
        #expect(try pending(f, at: "2026-12-01T09:00:00-05:00", lastCheck: "2026-12-01").isEmpty)
        #expect(try pending(f, at: "2026-12-02T03:00:00-05:00", lastCheck: "2026-12-01").isEmpty, "still Dec 1")
        #expect(try pending(f, at: "2026-12-02T04:30:00-05:00", lastCheck: "2026-12-01") == ["late"])
        var off = settings
        off.rolloverEnabled = false
        #expect(try pending(f, at: "2026-12-02T09:00:00-05:00", settings: off).isEmpty)
    }

    @Test func reschedulingKeepsTimeAndUnchecksSubtasks() throws {
        let f = try Fixture()
        let today = LocalDay("2026-12-01")!
        let task = try f.tasks.create(
            title: "x", dueDay: LocalDay("2026-11-28")!, dueTime: TimeOfDay(hour: 9), durationMinutes: 30)
        let sub = try f.tasks.addSubtask("a", to: task)
        try f.tasks.setSubtask(sub, completed: true)
        f.clock.advance()

        #expect(try service(f).apply([task.id: .today], today: today) == 1)
        #expect(task.dueDay == "2026-12-01")
        #expect(task.dueMinute == 540)
        #expect(task.durationMinutes == 30)
        #expect(sub.isCompleted == false)
        #expect(task.updatedAt == f.clock.now)
    }

    @Test(arguments: [
        (RolloverAction.tomorrow, "2026-12-02"), (.date(LocalDay("2026-12-10")!), "2026-12-10"),
    ])
    func otherDays(_ action: RolloverAction, _ expected: String) throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: LocalDay("2026-11-28")!)
        try service(f).apply([task.id: action], today: LocalDay("2026-12-01")!)
        #expect(task.dueDay == expected)
    }

    @Test func repeatingTasksMoveOnlyTheCurrentOccurrence() throws {
        let f = try Fixture()
        // Weekly on Friday, overdue from last Friday.
        let task = try f.tasks.create(
            title: "review", dueDay: LocalDay("2026-11-27")!, recurrence: .weekly(on: [.friday]))
        try service(f).apply([task.id: .today], today: LocalDay("2026-12-01")!)
        #expect(task.dueDay == "2026-12-01", "today, not the next Friday")
        #expect(task.recurrenceRule == .weekly(on: [.friday]), "the series is unchanged")
        #expect(!task.isCompleted)
    }

    @Test func removeDateClearsTheScheduleAndLeaveTouchesNothing() throws {
        let f = try Fixture()
        let removed = try f.tasks.create(
            title: "r", dueDay: LocalDay("2026-11-28")!, dueTime: TimeOfDay(hour: 9), recurrence: .daily)
        let left = try f.tasks.create(title: "l", dueDay: LocalDay("2026-11-28")!)
        let sub = try f.tasks.addSubtask("s", to: left)
        try f.tasks.setSubtask(sub, completed: true)
        let stamp = left.updatedAt
        f.clock.advance()

        #expect(try service(f).apply([removed.id: .removeDate, left.id: .leave], today: LocalDay("2026-12-01")!) == 1)
        #expect(removed.dueDay == nil)
        #expect(removed.dueMinute == nil)
        #expect(removed.recurrence == nil)
        #expect(left.dueDay == "2026-11-28")
        #expect(sub.isCompleted)
        #expect(left.updatedAt == stamp)
    }

    @Test func nothingLeftWhenAnotherDeviceRescheduledEverything() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: LocalDay("2026-11-30")!)
        #expect(try pending(f, at: "2026-12-01T09:00:00-05:00") == ["x"])
        // Another device moved it to today and sync merged that in.
        try f.tasks.schedule([task], on: LocalDay("2026-12-01")!)
        #expect(try pending(f, at: "2026-12-01T09:00:00-05:00").isEmpty)
    }
}
