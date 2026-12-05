import DaylineModels
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

@MainActor
@Suite struct TodayProgressTests {
    let today = LocalDay("2026-12-01")!

    @Test func countsDoneAgainstWhatsStillDue() throws {
        let f = try Fixture()
        let open = [
            try f.tasks.create(title: "a", dueDay: today, dueTime: TimeOfDay(hour: 9), durationMinutes: 90),
            try f.tasks.create(title: "b", dueDay: today.adding(days: -1)),
            // A duration without a time doesn't count, as in the timeline.
            try f.tasks.create(title: "c", dueDay: today, durationMinutes: 30),
        ]
        let progress = TodayProgress(open: open, doneToday: 1)
        #expect(progress == TodayProgress(done: 1, remaining: 3, plannedMinutes: 90))
        #expect(progress.total == 4)
        #expect(progress.fraction == 0.25)
        #expect(!progress.isClear)
    }

    @Test func emptyAndClearDays() {
        #expect(TodayProgress(done: 0, remaining: 0).fraction == 0)
        #expect(!TodayProgress(done: 0, remaining: 0).isClear)
        #expect(TodayProgress(done: 3, remaining: 0).fraction == 1)
        #expect(TodayProgress(done: 3, remaining: 0).isClear)
    }

    @Test(arguments: [(nil, 0.0), (10, 0), (15, 0), (30, 6), (60, 18), (180, 66), (600, 66)] as [(Int?, Double)])
    func longerBlocksAreTaller(minutes: Int?, extra: Double) {
        #expect(TaskCardMetrics.extraHeight(durationMinutes: minutes) == extra)
    }

    @Test func rowsKnowWhenATimedTaskEnds() throws {
        let f = try Fixture()
        let meeting = try f.tasks.create(
            title: "meeting", dueDay: today, dueTime: TimeOfDay(hour: 10), durationMinutes: 45)
        let metadata = TaskRowMetadata(task: meeting, today: today, contextListID: nil)
        #expect(metadata.durationMinutes == 45)
        #expect(metadata.endTime == TimeOfDay(hour: 10, minute: 45))
        // Running past midnight: the duration shows, the end time doesn't.
        let late = try f.tasks.create(title: "late", dueDay: today, dueTime: TimeOfDay(hour: 23), durationMinutes: 120)
        let lateRow = TaskRowMetadata(task: late, today: today, contextListID: nil)
        #expect(lateRow.durationMinutes == 120 && lateRow.endTime == nil)
    }
}
