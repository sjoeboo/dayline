import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct RecurringCompletionTests {
    let newYork = calendar("America/New_York")

    @Test func completingARepeatingTaskMovesItForwardAndUnchecksSubtasks() throws {
        // Tuesday 1 Dec 2026, 10:00 in New York.
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")))
        let task = try f.tasks.create(
            title: "Standup", dueDay: LocalDay("2026-12-01"), dueTime: TimeOfDay(hour: 9, minute: 30),
            durationMinutes: 15, recurrence: .everyWeekday)
        let notes = try f.tasks.addSubtask("Notes", to: task)
        try f.tasks.setSubtask(notes, completed: true)
        f.clock.advance()

        try f.tasks.complete(task)

        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 570, "time is kept")
        #expect(task.durationMinutes == 15, "duration is kept")
        #expect(!task.isCompleted)
        #expect(task.completedAt == nil)
        #expect(!notes.isCompleted, "subtasks reset on repeat")
        #expect(task.updatedAt == f.clock.now)
        #expect(try f.titles(TaskQueries.completed()) == [])
    }

    @Test func resetSubtasksCanBeTurnedOff() throws {
        let advancer = ScheduleRecurrenceAdvancer(calendar: newYork, resetSubtasksOnRepeat: false)
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")), recurrence: advancer)
        let task = try f.tasks.create(title: "Gym", dueDay: LocalDay("2026-12-01"), recurrence: .daily)
        let warmup = try f.tasks.addSubtask("Warm up", to: task)
        try f.tasks.setSubtask(warmup, completed: true)

        try f.tasks.complete(task)
        #expect(task.dueDay == "2026-12-02")
        #expect(warmup.isCompleted)
    }

    @Test func overdueRepeatingTaskSkipsForwardUsingTheLogicalDay() throws {
        // 01:30 on Thursday 3 Dec: with the day ending at 04:00 it's still logically Wednesday 2 Dec.
        let f = try Fixture(clock: TestClock(instant("2026-12-03T01:30:00-05:00")))
        let task = try f.tasks.create(title: "Water plants", dueDay: LocalDay("2026-11-20"), recurrence: .daily)

        try f.tasks.complete(task)
        #expect(task.dueDay == "2026-12-02")
    }

    @Test func dayEndsAtHourIsConfigurable() throws {
        let advancer = ScheduleRecurrenceAdvancer(calendar: newYork, dayEndsAtHour: 0)
        let f = try Fixture(clock: TestClock(instant("2026-12-03T01:30:00-05:00")), recurrence: advancer)
        let task = try f.tasks.create(title: "Water plants", dueDay: LocalDay("2026-11-20"), recurrence: .daily)

        try f.tasks.complete(task)
        #expect(task.dueDay == "2026-12-03")
    }

    @Test func repeatingTaskWithoutADueDayStartsFromToday() throws {
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")))
        let task = try f.tasks.create(title: "Review", recurrence: .weekly(on: [.friday]))
        try f.tasks.complete(task)
        #expect(task.dueDay == "2026-12-04")
    }

    @Test func unreadableRuleCompletesNormally() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "Broken", dueDay: LocalDay("2026-12-01"))
        task.recurrence = Data("not json".utf8)
        try f.tasks.complete(task)
        #expect(task.isCompleted)
        #expect(task.dueDay == "2026-12-01")
    }

    @Test func nonRepeatingTasksStillComplete() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "Once", dueDay: LocalDay("2026-12-01"))
        try f.tasks.complete(task)
        #expect(task.isCompleted)
    }

    @Test func undoingARepeatingCompletionRestoresTheOccurrence() throws {
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")))
        let task = try f.tasks.create(
            title: "Standup", dueDay: LocalDay("2026-12-01"), dueTime: TimeOfDay(hour: 9, minute: 30),
            recurrence: .everyWeekday)
        let notes = try f.tasks.addSubtask("Notes", to: task)
        let agenda = try f.tasks.addSubtask("Agenda", to: task)
        try f.tasks.setSubtask(notes, completed: true)

        let snapshots = try f.tasks.completeUndoably([task])
        #expect(task.dueDay == "2026-12-02")
        #expect(try f.count(Completion.self) == 1)

        f.clock.advance()
        try f.tasks.undoCompletion(snapshots)
        #expect(task.dueDay == "2026-12-01")
        #expect(task.dueMinute == 570)
        #expect(!task.isCompleted)
        #expect(notes.isCompleted, "checked subtasks come back")
        #expect(!agenda.isCompleted)
        #expect(try f.count(Completion.self) == 0, "the recorded completion is taken back")
        #expect(task.updatedAt == f.clock.now)
    }

    @Test func undoingAnOrdinaryCompletionReopensAndSkipsAlreadyDoneTasks() throws {
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")))
        let once = try f.tasks.create(title: "Once", dueDay: LocalDay("2026-12-01"))
        let done = try f.tasks.create(title: "Done")
        try f.tasks.complete(done)

        let snapshots = try f.tasks.completeUndoably([once, done])
        #expect(snapshots.map(\.title) == ["Once"])
        #expect(once.isCompleted)

        try f.tasks.undoCompletion(snapshots)
        #expect(!once.isCompleted)
        #expect(once.completedAt == nil)
        #expect(once.dueDay == "2026-12-01")
        #expect(done.isCompleted, "a task that was already done stays done")
        #expect(try f.count(Completion.self) == 1)
    }
}
