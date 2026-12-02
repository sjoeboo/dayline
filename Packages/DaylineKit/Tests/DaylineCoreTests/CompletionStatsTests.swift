import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

struct CompletionStatsTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2  // Monday
        return calendar
    }()
    let today = LocalDay("2026-12-03")!  // Thursday

    func at(_ day: String, hour: Int = 12) -> Date {
        LocalDay(day)!.startDate(in: calendar).addingTimeInterval(Double(hour) * 3600)
    }

    func done(_ day: String, hour: Int = 12, task: UUID? = nil, title: String = "t", repeating: Bool = false)
        -> CompletionSnapshot
    {
        CompletionSnapshot(taskID: task, title: title, completedAt: at(day, hour: hour), wasRepeating: repeating)
    }

    @Test func countsDaysWeekAndTotals() {
        let stats = CompletionStats(
            [done("2026-12-03"), done("2026-12-03"), done("2026-12-01"), done("2026-11-29"), done("2026-10-01")],
            today: today, calendar: calendar, days: 7)
        #expect(stats.recentDays.count == 7)
        #expect(stats.recentDays.last?.count == 2)
        #expect(stats.recentDays.first?.day == LocalDay("2026-11-27"))
        #expect(stats.today == 2)
        #expect(stats.thisWeek == 3)  // Mon 30 Nov – Thu 3 Dec
        #expect(stats.total == 5)
    }

    @Test func earlyMorningCountsForTheDayBefore() {
        // 1 AM on the 3rd, with the day ending at 4 AM: the 2nd.
        let stats = CompletionStats([done("2026-12-03", hour: 1)], today: today, calendar: calendar, dayEndsAtHour: 4)
        #expect(stats.today == 0)
        #expect(stats.recentDays.first { $0.day == LocalDay("2026-12-02") }?.count == 1)
    }

    @Test func streaks() {
        let days = ["2026-12-02", "2026-12-01", "2026-11-30", "2026-11-20", "2026-11-19", "2026-11-18", "2026-11-17"]
        let stats = CompletionStats(days.map { done($0) }, today: today, calendar: calendar)
        #expect(stats.currentStreak == 3)  // nothing yet today; counts back from yesterday
        #expect(stats.bestStreak == 4)
        let broken = CompletionStats([done("2026-11-30")], today: today, calendar: calendar)
        #expect(broken.currentStreak == 0)
    }

    @Test func habitsRankRepeatingTasks() {
        let water = UUID()
        let gym = UUID()
        let stats = CompletionStats(
            [
                done("2026-12-03", task: water, title: "Water plants", repeating: true),
                done("2026-12-01", task: water, title: "Water plants", repeating: true),
                done("2026-12-02", task: gym, title: "Gym", repeating: true),
                done("2026-12-02", task: UUID(), title: "One-off"),
            ], today: today, calendar: calendar)
        #expect(stats.habits.map(\.title) == ["Water plants", "Gym"])
        #expect(stats.habits.first?.count == 2)
        #expect(stats.habits.first?.lastDone == today)
    }

    @MainActor
    @Test func repositoryRecordsAndTakesBackCompletions() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "One-off")
        try f.tasks.complete(task)
        #expect(try f.context.fetchCount(FetchDescriptor<Completion>()) == 1)
        try f.tasks.uncomplete(task)
        #expect(try f.context.fetchCount(FetchDescriptor<Completion>()) == 0)

        let habit = try f.tasks.create(title: "Daily", dueDay: today)
        habit.recurrenceRule = .daily
        try f.tasks.complete(habit)
        try f.tasks.complete(habit)
        let completions = try f.context.fetch(FetchDescriptor<Completion>())
        #expect(completions.count == 2)
        #expect(completions.allSatisfy { $0.wasRepeating && $0.taskID == habit.id })
    }
}
