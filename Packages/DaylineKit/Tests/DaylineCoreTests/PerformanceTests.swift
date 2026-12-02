import DaylineCore
import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

/// Budgets from PROJECT.md §6: 10k tasks stay responsive; the parser stays under 5 ms per keystroke. Timings are
/// printed so regressions show up in the log; the bounds are generous because CI machines and debug builds vary.
@MainActor
struct PerformanceTests {
    let today = LocalDay("2026-12-01")!
    let now = Date(timeIntervalSince1970: 1_796_126_400)

    private func time<T>(_ label: String, _ body: () throws -> T) rethrows -> (T, Double) {
        let start = ContinuousClock.now
        let result = try body()
        let elapsed = start.duration(to: .now)
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("⏱ \(label): \(String(format: "%.1f", ms)) ms")
        return (result, ms)
    }

    @Test func tenThousandTasks() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: CurrentSchema.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        _ = try time("seed 10k tasks / 300 lists") {
            try StressData.seed(context, today: today, now: now)
        }
        #expect(try context.fetchCount(FetchDescriptor<TodoTask>()) == 10_000)

        let fresh = ModelContext(container)
        let (todayTasks, todayMs) = try time("fetch Today") {
            try fresh.fetch(TaskQueries.descriptor(for: .smart(.today), today: today))
        }
        let (inboxCount, countMs) = try time("count Inbox") {
            try fresh.fetchCount(TaskQueries.descriptor(for: .smart(.inbox), today: today))
        }
        let (_, upcomingMs) = try time("fetch Upcoming") {
            try fresh.fetch(TaskQueries.descriptor(for: .smart(.upcoming), today: today))
        }
        let (completed, completedMs) = try time("fetch Completed") {
            try fresh.fetch(TaskQueries.descriptor(for: .smart(.completed), today: today))
        }
        let (_, groupMs) = time("split Today") { TaskGrouping.splitToday(todayTasks, today: today) }
        let lists = try fresh.fetch(FetchDescriptor<TaskList>())
        let (_, badgesMs) = time("sidebar badges, all 300 lists") { lists.reduce(0) { $0 + $1.openTaskCount } }
        #expect(badgesMs < 1_500)
        #expect(!todayTasks.isEmpty)
        #expect(inboxCount > 0)
        #expect(completed.count <= TaskQueries.completedLimit)
        #expect(todayMs < 1_000)
        #expect(countMs < 500)
        #expect(upcomingMs < 1_000)
        #expect(completedMs < 1_000)
        #expect(groupMs < 200)
    }

    @Test func parserStaysUnderFiveMillisecondsPerKeystroke() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let context = ParserContext(now: now, calendar: calendar, knownListNames: ["Home", "Side Projects"])
        let inputs = [
            "standup every weekday 9:30 for 15m @work", "pay rent every month on the 1st #Home !3",
            "birthday dec 12 every year @🎉", "gym every mon, wed, fri 7pm", "renew passport in 3 weeks",
        ]
        // Every prefix, as typed.
        let keystrokes = inputs.flatMap { input in (1...input.count).map { String(input.prefix($0)) } }
        let (_, ms) = time("parse \(keystrokes.count) keystrokes") {
            for text in keystrokes { _ = QuickAddParser.parse(text, context: context) }
        }
        let perKeystroke = ms / Double(keystrokes.count)
        print("⏱ parser: \(String(format: "%.3f", perKeystroke)) ms per keystroke")
        #expect(perKeystroke < 5)
    }
}
