import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct TaskRepositoryTests {
    @Test func createsInInboxAndListsAppendingInOrder() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Home")
        let first = try f.tasks.create(title: "a")
        let second = try f.tasks.create(title: "b")
        let inList = try f.tasks.create(title: "c", list: list)

        #expect(first.list == nil)
        #expect(second.sortOrder > first.sortOrder)
        #expect(inList.list === list)
        #expect(inList.sortOrder == 0)
        #expect(first.createdAt == f.clock.now)
        #expect(try f.titles(TaskQueries.inbox()) == ["a", "b"])
    }

    @Test func createDropsTimeWithoutDayAndDurationWithoutTime() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueTime: TimeOfDay(hour: 9), durationMinutes: 30)
        #expect(task.dueMinute == nil)
        #expect(task.durationMinutes == nil)
        let timed = try f.tasks.create(
            title: "y", dueDay: LocalDay("2026-12-01"), dueTime: TimeOfDay(hour: 9), durationMinutes: 30)
        #expect(timed.dueMinute == 540)
        #expect(timed.durationMinutes == 30)
    }

    @Test func updateStampsUpdatedAt() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "old")
        f.clock.advance()
        try f.tasks.update(task) { $0.title = "new" }
        #expect(task.title == "new")
        #expect(task.updatedAt == f.clock.now)
        #expect(task.createdAt < task.updatedAt)
    }

    @Test func moveBetweenListsAppendsAtTheEnd() throws {
        let f = try Fixture()
        let work = try f.organization.createList(name: "Work")
        try f.tasks.create(title: "existing", list: work)
        let task = try f.tasks.create(title: "move me")
        f.clock.advance()

        try f.tasks.move(task, to: work)
        #expect(task.list === work)
        #expect(task.sortOrder == 1)
        #expect(task.updatedAt == f.clock.now)
        #expect(try f.titles(TaskQueries.tasks(in: work)) == ["existing", "move me"])

        try f.tasks.move(task, to: nil)
        #expect(try f.titles(TaskQueries.inbox()) == ["move me"])
    }

    @Test func reorderInsertsBetweenNeighbours() throws {
        let f = try Fixture()
        let a = try f.tasks.create(title: "a")
        try f.tasks.create(title: "b")
        let c = try f.tasks.create(title: "c")
        f.clock.advance()

        let current = try f.context.fetch(TaskQueries.inbox())
        try f.tasks.reorder(c, to: 1, in: current)
        #expect(try f.titles(TaskQueries.inbox()) == ["a", "c", "b"])
        #expect(c.sortOrder == 0.5)
        #expect(c.updatedAt == f.clock.now)
        #expect(a.updatedAt < f.clock.now, "neighbours aren't touched")
    }

    @Test func completeAndUncomplete() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x")
        let subtask = try f.tasks.addSubtask("s", to: task)
        f.clock.advance()

        try f.tasks.complete(task)
        #expect(task.isCompleted)
        #expect(task.completedAt == f.clock.now)
        #expect(!subtask.isCompleted, "completing the parent leaves subtasks alone")
        #expect(try f.titles(TaskQueries.completed()) == ["x"])
        #expect(try f.titles(TaskQueries.inbox()) == [])

        f.clock.advance()
        try f.tasks.uncomplete(task)
        #expect(!task.isCompleted)
        #expect(task.completedAt == nil)
        #expect(task.updatedAt == f.clock.now)
    }

    @Test func completingAllSubtasksDoesNotCompleteTheParent() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x")
        for subtask in [try f.tasks.addSubtask("1", to: task), try f.tasks.addSubtask("2", to: task)] {
            try f.tasks.setSubtask(subtask, completed: true)
        }
        #expect(!task.isCompleted)
    }

    @Test func repeatingTasksGoThroughTheRecurrenceAdvancer() throws {
        let advancer = SpyAdvancer(handles: true)
        let f = try Fixture(recurrence: advancer)
        let repeating = try f.tasks.create(title: "repeat")
        repeating.recurrenceRule = RecurrenceRule()
        let plain = try f.tasks.create(title: "plain")

        try f.tasks.complete(repeating)
        try f.tasks.complete(plain)

        #expect(advancer.advanced == ["repeat"])
        #expect(!repeating.isCompleted, "an advanced task stays open")
        #expect(repeating.updatedAt == f.clock.now)
        #expect(plain.isCompleted)
    }

    @Test func stubAdvancerCompletesRepeatingTasks() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "repeat")
        task.recurrenceRule = RecurrenceRule()
        try f.tasks.complete(task)
        #expect(task.isCompleted)
    }

    @Test func subtasksAppendReorderAndStampTheParent() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x")
        let one = try f.tasks.addSubtask("1", to: task)
        try f.tasks.addSubtask("2", to: task)
        let three = try f.tasks.addSubtask("3", to: task)
        #expect(task.orderedSubtasks.map(\.title) == ["1", "2", "3"])

        f.clock.advance()
        try f.tasks.reorderSubtask(three, to: 0, in: task.orderedSubtasks)
        #expect(task.orderedSubtasks.map(\.title) == ["3", "1", "2"])
        #expect(task.updatedAt == f.clock.now)

        f.clock.advance()
        try f.tasks.deleteSubtask(one)
        #expect(task.orderedSubtasks.map(\.title) == ["3", "2"])
        #expect(task.updatedAt == f.clock.now)
        #expect(try f.count(Subtask.self) == 2)
    }

    @Test func deletingATaskCascadesToSubtasksAndKeepsTags() throws {
        let f = try Fixture()
        let tag = try f.organization.tag(named: "work")
        let task = try f.tasks.create(title: "x", tags: [tag])
        try f.tasks.addSubtask("s", to: task)

        try f.tasks.delete(task)
        #expect(try f.count(TodoTask.self) == 0)
        #expect(try f.count(Subtask.self) == 0)
        #expect(try f.count(DaylineModels.Tag.self) == 1)
        #expect(tag.tasks?.isEmpty ?? true)
    }
}

@MainActor
final class SpyAdvancer: RecurrenceAdvancing {
    let handles: Bool
    var advanced: [String] = []
    init(handles: Bool) { self.handles = handles }

    func advance(_ task: TodoTask, completedAt: Date) -> Bool {
        advanced.append(task.title)
        return handles
    }
}
