import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct WidgetDataTests {
    let today = LocalDay("2026-12-01")!

    func task(_ title: String, _ day: String, minute: Int? = nil, priority: Priority = .none) -> WidgetTask {
        WidgetTask(id: UUID(), title: title, dueDay: LocalDay(day)!, dueMinute: minute, priority: priority)
    }

    @Test(arguments: [
        (count: 3, lines: 5, shown: 3, more: 0),  // room to spare
        (count: 5, lines: 5, shown: 5, more: 0),  // exactly full: no footer needed
        (count: 6, lines: 5, shown: 4, more: 2),  // footer takes the fifth row
        (count: 2, lines: 1, shown: 0, more: 2),  // only room for the footer
        (count: 2, lines: 0, shown: 0, more: 2),
    ])
    func fitLeavesARowForTheMoreCount(count: Int, lines: Int, shown: Int, more: Int) {
        let fitted = WidgetData.fit(Array(0..<count), lines: lines)
        #expect(fitted.shown == Array(0..<shown))
        #expect(fitted.more == more)
    }

    @Test func todaySplitsOverdueAndOrdersByTimeThenPriority() {
        let tasks = [
            task("late", "2026-11-29"), task("later", "2026-11-30"), task("pm", "2026-12-01", minute: 900),
            task("am", "2026-12-01", minute: 540), task("allday-low", "2026-12-01", priority: .low),
            task("allday-high", "2026-12-01", priority: .high), task("tomorrow", "2026-12-02"),
        ]
        let split = WidgetData.today(tasks, today: today)
        #expect(split.overdue.map(\.title) == ["late", "later"])
        #expect(split.today.map(\.title) == ["allday-high", "allday-low", "am", "pm"])
    }

    @Test func upcomingGroupsTheNextSevenDays() {
        let tasks = [
            task("a", "2026-12-01"), task("b", "2026-12-03"), task("c", "2026-12-03", minute: 60),
            task("d", "2026-12-08"), task("old", "2026-11-30"),
        ]
        let groups = WidgetData.upcoming(tasks, from: today)
        #expect(groups.map(\.day.string) == ["2026-12-01", "2026-12-03"])
        #expect(groups[1].tasks.map(\.title) == ["b", "c"])
    }

    @Test func fetchFiltersByListAndTag() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let urgent = try f.organization.tag(named: "urgent")
        try f.tasks.create(title: "in home", list: home, dueDay: today)
        try f.tasks.create(title: "tagged", dueDay: today, tags: [urgent])
        try f.tasks.create(title: "later", dueDay: today.adding(days: 10))
        try f.tasks.create(title: "undated")
        let done = try f.tasks.create(title: "done", dueDay: today)
        try f.tasks.complete(done)

        let through = today.adding(days: 7)
        #expect(
            Set(try WidgetData.fetch(f.context, filter: .all, through: through).map(\.title)) == ["in home", "tagged"])
        #expect(try WidgetData.fetch(f.context, filter: .list(home.id), through: through).map(\.title) == ["in home"])
        #expect(try WidgetData.fetch(f.context, filter: .tag(urgent.id), through: through).map(\.title) == ["tagged"])
    }

    @Test func addTaskParsesLikeQuickAdd() throws {
        let f = try Fixture()
        let context = ParserContext(
            now: instant("2026-12-01T10:00:00-05:00"), calendar: calendar("America/New_York"))
        let task = try #require(
            try AddTaskAction.add(
                "call mom tomorrow 5pm #Family !2", context: context, tasks: f.tasks, organization: f.organization))
        #expect(task.title == "call mom")
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 17 * 60)
        #expect(task.list?.name == "Family")
        #expect(task.priorityLevel == .medium)
        #expect(
            try AddTaskAction.add("tomorrow", context: context, tasks: f.tasks, organization: f.organization) == nil)
    }
}
