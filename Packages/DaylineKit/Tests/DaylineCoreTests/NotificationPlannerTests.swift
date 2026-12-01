import DaylineModels
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// PROJECT.md §5.9. New York; "now" is Tuesday 1 December 2026, 10:00.
struct NotificationPlannerTests {
    let ny = calendar("America/New_York")
    let now = instant("2026-12-01T10:00:00-05:00")
    let id = UUID()

    func plan(
        _ tasks: [NotificationTaskInput], settings: NotificationSettings = NotificationSettings(), at: Date? = nil
    )
        -> [PlannedNotification]
    {
        NotificationPlanner.plan(tasks, settings: settings, now: at ?? now, calendar: ny)
    }

    func task(_ day: String, minute: Int? = nil, offsets: [Int] = []) -> NotificationTaskInput {
        NotificationTaskInput(id: id, title: "T", dueDay: LocalDay(day)!, dueMinute: minute, reminderOffsets: offsets)
    }

    @Test(arguments: [
        ([0], ["2026-12-01T15:00:00-05:00"]),
        ([15, 0], ["2026-12-01T14:45:00-05:00", "2026-12-01T15:00:00-05:00"]),
        ([60, 1440], ["2026-11-30T15:00:00-05:00", "2026-12-01T14:00:00-05:00"]),
        ([5, 5, -3], ["2026-12-01T14:55:00-05:00"]),
    ])
    func timedOffsets(_ offsets: [Int], _ expected: [String]) {
        let fires = plan([task("2026-12-01", minute: 15 * 60, offsets: offsets)]).map(\.fireDate)
        // The day-before reminder is already past, so it's left out.
        #expect(fires == expected.map(instant).filter { $0 > now })
    }

    @Test func timedWithoutOffsetsFiresAtDueTimeUnlessTurnedOff() {
        #expect(plan([task("2026-12-01", minute: 15 * 60)]).map(\.offset) == [0])
        var settings = NotificationSettings()
        settings.remindAtDueTime = false
        #expect(plan([task("2026-12-01", minute: 15 * 60)], settings: settings).isEmpty)
    }

    @Test func allDayUsesTheAllDayTime() {
        #expect(plan([task("2026-12-02")]).isEmpty, "off by default without offsets")
        var settings = NotificationSettings()
        settings.remindAllDayTasks = true
        settings.allDayReminderMinute = 8 * 60
        #expect(
            plan([task("2026-12-02")], settings: settings).map(\.fireDate) == [instant("2026-12-02T08:00:00-05:00")])
        #expect(
            plan([task("2026-12-03", offsets: [1440])]).map(\.fireDate) == [instant("2026-12-02T09:00:00-05:00")],
            "own offsets count from 09:00")
    }

    @Test func pastRemindersAreDropped() {
        #expect(plan([task("2026-12-01", minute: 9 * 60)]).isEmpty)
        #expect(plan([task("2026-11-20", minute: 18 * 60)]).isEmpty)
    }

    @Test func dstSpringForwardUsesTheNextValidInstant() {
        // 02:30 doesn't exist on 8 March 2026 in New York.
        let fires = plan([task("2026-03-08", minute: 150)], at: instant("2026-03-07T12:00:00-05:00")).map(\.fireDate)
        #expect(fires == [instant("2026-03-08T03:30:00-04:00")])
    }

    @Test func dstFallBackKeepsWallClock() {
        let fires = plan([task("2026-11-01", minute: 9 * 60)], at: instant("2026-10-31T12:00:00-04:00")).map(\.fireDate)
        #expect(fires == [instant("2026-11-01T09:00:00-05:00")])
    }

    @Test func capsAtTheSoonestSixty() {
        let tasks = (0..<100).map { index in
            NotificationTaskInput(
                id: UUID(), title: "\(index)", dueDay: LocalDay("2026-12-02")!.adding(days: index), dueMinute: 600)
        }
        let planned = plan(tasks.shuffled())
        #expect(planned.count == 60)
        #expect(planned.first?.title == "0")
        #expect(planned.last?.title == "59")
    }

    @Test func disabledPlansNothing() {
        var settings = NotificationSettings()
        settings.enabled = false
        #expect(plan([task("2026-12-01", minute: 15 * 60)], settings: settings).isEmpty)
    }

    @Test func idsAreStableAndParseBack() {
        let planned = plan([task("2026-12-01", minute: 15 * 60, offsets: [30])])
        #expect(planned.map(\.id) == ["task-\(id.uuidString)-30"])
        #expect(PlannedNotification.taskID(fromRequestID: planned[0].id) == id)
        #expect(PlannedNotification.taskID(fromRequestID: "snooze-\(id.uuidString)-123") == id)
        #expect(PlannedNotification.taskID(fromRequestID: "other") == nil)
    }

    @MainActor
    @Test func repeatingTasksPlanOnlyTheCurrentOccurrence() throws {
        let f = try Fixture(clock: TestClock(now))
        let model = try f.tasks.create(
            title: "standup", dueDay: LocalDay("2026-12-02")!, dueTime: TimeOfDay(hour: 9), recurrence: .daily)
        let planned = plan([try #require(NotificationTaskInput(model))])
        #expect(planned.map(\.fireDate) == [instant("2026-12-02T09:00:00-05:00")])
        try f.tasks.complete(model)
        #expect(model.dueDay == "2026-12-03", "advanced")
        #expect(
            plan([try #require(NotificationTaskInput(model))]).map(\.fireDate) == [instant("2026-12-03T09:00:00-05:00")]
        )
    }

    @MainActor
    @Test func completedAndUndatedTasksDontNotify() throws {
        let f = try Fixture()
        let done = try f.tasks.create(title: "d", dueDay: LocalDay("2026-12-02")!, dueTime: TimeOfDay(hour: 9))
        try f.tasks.complete(done)
        #expect(NotificationTaskInput(done) == nil)
        #expect(NotificationTaskInput(try f.tasks.create(title: "u")) == nil)
    }

    // MARK: Diff

    func planned(_ offset: Int, fire: String, title: String = "T") -> PlannedNotification {
        PlannedNotification(
            id: PlannedNotification.id(task: id, offset: offset), taskID: id, fireDate: instant(fire), title: title,
            offset: offset, dueDay: LocalDay("2026-12-01")!, dueMinute: 900, listName: nil)
    }

    @Test func diffAddsOnlyWhatsMissingOrChanged() {
        let keep = planned(0, fire: "2026-12-01T15:00:00-05:00")
        let moved = planned(15, fire: "2026-12-01T14:45:00-05:00")
        let pending = [
            PendingNotification(id: keep.id, fireDate: keep.fireDate, title: "T"),
            PendingNotification(id: moved.id, fireDate: instant("2026-12-01T13:45:00-05:00"), title: "T"),
            PendingNotification(id: "task-\(UUID().uuidString)-0", fireDate: nil, title: "gone"),
        ]
        let result = NotificationDiff.diff(desired: [keep, moved], pending: pending, liveTaskIDs: [id])
        #expect(result.add == [moved])
        #expect(result.remove.count == 2)
        #expect(result.remove.contains(moved.id))
        #expect(!result.remove.contains(keep.id))
    }

    @Test func retitledReminderIsReplaced() {
        let renamed = planned(0, fire: "2026-12-01T15:00:00-05:00", title: "New")
        let pending = [PendingNotification(id: renamed.id, fireDate: renamed.fireDate, title: "Old")]
        let result = NotificationDiff.diff(desired: [renamed], pending: pending, liveTaskIDs: [id])
        #expect(result.add == [renamed])
        #expect(result.remove == [renamed.id])
    }

    @Test func snoozesStayUnlessTheirTaskIsDone() {
        let snooze = PendingNotification(id: "snooze-\(id.uuidString)-1", fireDate: nil, title: "T")
        let foreign = PendingNotification(id: "someone-else", fireDate: nil, title: "x")
        #expect(NotificationDiff.diff(desired: [], pending: [snooze, foreign], liveTaskIDs: [id]).remove.isEmpty)
        #expect(NotificationDiff.diff(desired: [], pending: [snooze, foreign], liveTaskIDs: []).remove == [snooze.id])
    }
}

@MainActor
struct NotificationActionTests {
    let today = LocalDay("2026-12-01")!

    @Test func completeFinishesOrAdvances() throws {
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")))
        let once = try f.tasks.create(title: "once", dueDay: today, dueTime: TimeOfDay(hour: 15))
        let daily = try f.tasks.create(title: "daily", dueDay: today, dueTime: TimeOfDay(hour: 9), recurrence: .daily)
        try NotificationActionHandler.apply(.complete, to: once, repository: f.tasks, today: today)
        try NotificationActionHandler.apply(.complete, to: daily, repository: f.tasks, today: today)
        #expect(once.isCompleted)
        #expect(!daily.isCompleted)
        #expect(daily.dueDay == "2026-12-02")
        // Completing again (e.g. a second device's notification) doesn't reopen it.
        try NotificationActionHandler.apply(.complete, to: once, repository: f.tasks, today: today)
        #expect(once.isCompleted)
    }

    @Test func tomorrowKeepsTheTime() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: today, dueTime: TimeOfDay(hour: 15))
        try NotificationActionHandler.apply(.tomorrow, to: task, repository: f.tasks, today: today)
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 900)
    }

    @Test func snoozesLeaveTheTaskAlone() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: today, dueTime: TimeOfDay(hour: 15))
        #expect(try NotificationActionHandler.apply(.snooze10, to: task, repository: f.tasks, today: today) == 10)
        #expect(try NotificationActionHandler.apply(.snooze60, to: task, repository: f.tasks, today: today) == 60)
        #expect(task.dueDay == today.string)
    }
}
