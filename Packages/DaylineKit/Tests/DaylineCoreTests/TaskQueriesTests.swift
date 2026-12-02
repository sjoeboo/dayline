import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct TaskQueriesTests {
    /// 01:30 on Sunday 8 March 2026 in New York, the night DST starts. With the day ending at 04:00 the
    /// logical today is still Saturday 7 March.
    let now = instant("2026-03-08T01:30:00-05:00")
    let newYork = calendar("America/New_York")

    @Test func todayIncludesOverdueAndRespectsTheRolloverHour() throws {
        let f = try Fixture()
        let today = LogicalDay.today(now: now, calendar: newYork)
        #expect(today.string == "2026-03-07")

        try f.tasks.create(title: "overdue", dueDay: LocalDay("2026-03-06"))
        try f.tasks.create(title: "today timed", dueDay: LocalDay("2026-03-07"), dueTime: TimeOfDay(hour: 9))
        try f.tasks.create(title: "today all-day", dueDay: LocalDay("2026-03-07"))
        try f.tasks.create(title: "calendar today", dueDay: LocalDay("2026-03-08"))
        try f.tasks.create(title: "undated")
        let done = try f.tasks.create(title: "done overdue", dueDay: LocalDay("2026-03-05"))
        try f.tasks.complete(done)

        #expect(try f.titles(TaskQueries.today(today)) == ["overdue", "today all-day", "today timed"])
        #expect(try f.titles(TaskQueries.overdue(today)) == ["overdue"])

        // After 04:00 the logical day turns over and Sunday's task joins Today.
        let later = LogicalDay.today(now: instant("2026-03-08T04:00:00-04:00"), calendar: newYork)
        #expect(try f.titles(TaskQueries.today(later)).contains("calendar today"))
        #expect(try f.titles(TaskQueries.overdue(later)) == ["overdue", "today all-day", "today timed"])
    }

    @Test func upcomingCoversFourteenDaysFromToday() throws {
        let f = try Fixture()
        let today = LocalDay("2026-03-07")!
        try f.tasks.create(title: "yesterday", dueDay: today.adding(days: -1))
        try f.tasks.create(title: "day 0", dueDay: today)
        try f.tasks.create(title: "day 13", dueDay: today.adding(days: 13))
        try f.tasks.create(title: "day 14", dueDay: today.adding(days: 14))
        try f.tasks.create(title: "undated")

        #expect(try f.titles(TaskQueries.upcoming(from: today)) == ["day 0", "day 13"])
        #expect(try f.titles(TaskQueries.upcoming(from: today, days: 15)) == ["day 0", "day 13", "day 14"])
    }

    @Test func listAndTagFilters() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let work = try f.organization.createList(name: "Work")
        let urgent = try f.organization.tag(named: "urgent")
        let other = try f.organization.tag(named: "other")

        try f.tasks.create(title: "home urgent", list: home, tags: [urgent])
        try f.tasks.create(title: "home other", list: home, tags: [other])
        try f.tasks.create(title: "work urgent", list: work, tags: [urgent, other])
        let doneUrgent = try f.tasks.create(title: "done urgent", list: home, tags: [urgent])
        try f.tasks.complete(doneUrgent)
        try f.tasks.create(title: "inbox")

        #expect(try f.titles(TaskQueries.tasks(in: home)) == ["home urgent", "home other"])
        #expect(try f.titles(TaskQueries.tasks(in: work)) == ["work urgent"])
        #expect(try f.titles(TaskQueries.tasks(taggedWith: urgent)) == ["home urgent", "work urgent"])
        #expect(try f.titles(TaskQueries.inbox()) == ["inbox"])
    }

    @Test func completedIsMostRecentFirst() throws {
        let f = try Fixture()
        let first = try f.tasks.create(title: "first")
        let second = try f.tasks.create(title: "second")
        try f.tasks.complete(first)
        f.clock.advance()
        try f.tasks.complete(second)
        #expect(try f.titles(TaskQueries.completed()) == ["second", "first"])
    }
}

@MainActor
struct ContainerAndPreviewTests {
    @Test func inMemoryContainersAreIsolated() throws {
        let one = try Fixture()
        let two = try Fixture()
        try one.tasks.create(title: "only here")
        #expect(try one.count(TodoTask.self) == 1)
        #expect(try two.count(TodoTask.self) == 0)
    }

    @Test func previewDataSeeds() throws {
        let container = try PreviewData.container(
            now: instant("2026-12-01T10:00:00-05:00"), calendar: calendar("America/New_York"))
        let context = container.mainContext
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<TaskList>()) == 5)
        #expect(try context.fetchCount(FetchDescriptor<DaylineModels.Tag>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<TodoTask>()) == 18)
        #expect(try context.fetchCount(FetchDescriptor<Subtask>()) == 5)
        let today = try context.fetch(TaskQueries.today(LocalDay("2026-12-01")!)).map(\.title)
        #expect(today == ["Pay rent", "Call the dentist", "Gym", "Write the release notes", "Groceries"])
        // The groceries checklist (D42) stays out of the agenda's Unscheduled tray.
        let unscheduled = Set(try context.fetch(TaskQueries.unscheduled()).map(\.title))
        #expect(unscheduled == ["Process inbox", "Finish the novel", "Book flights for spring"])
    }
}
