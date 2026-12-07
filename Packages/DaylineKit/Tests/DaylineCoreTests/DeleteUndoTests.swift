import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct DeleteUndoTests {
    @Test func restoreBringsBackTheTaskUnderANewID() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let tag = DaylineModels.Tag(name: "errands")
        f.context.insert(tag)
        let task = try f.tasks.create(
            title: "Buy paint", list: home, dueDay: LocalDay("2026-12-08")!, dueTime: TimeOfDay(hour: 9),
            priority: .high, tags: [tag], notesMarkdown: "Satin, not gloss")
        let brush = try f.tasks.addSubtask("brush", to: task)
        try f.tasks.setSubtask(brush, completed: true)
        _ = try f.tasks.addSubtask("tape", to: task)
        let oldID = task.id

        let deleted = try f.tasks.deleteForUndo([task])
        #expect(try f.count(TodoTask.self) == 0)
        #expect(try f.count(Subtask.self) == 0)

        let restored = try #require(try f.tasks.restore(deleted).first)
        #expect(restored.id != oldID, "a new ID, so a server tombstone for the old one can't delete it again")
        #expect(restored.title == "Buy paint")
        #expect(restored.notesMarkdown == "Satin, not gloss")
        #expect(restored.list === home)
        #expect(restored.dueDay == "2026-12-08")
        #expect(restored.dueMinute == 9 * 60)
        #expect(restored.priority == Priority.high.rawValue)
        #expect((restored.tags ?? []).map(\.id) == [tag.id])
        #expect(restored.orderedSubtasks.map(\.title) == ["brush", "tape"])
        #expect(restored.orderedSubtasks.map(\.isCompleted) == [true, false])
    }

    @Test func restoreGoesToTheInboxWhenTheListIsGone() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let task = try f.tasks.create(title: "a", list: home)
        let deleted = try f.tasks.deleteForUndo([task])
        try f.organization.delete(home)
        let restored = try f.tasks.restore(deleted)
        #expect(restored.first?.list == nil)
    }

    @Test func restoreMovesCompletionsToTheNewID() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "done", dueDay: LocalDay("2026-12-07")!)
        try f.tasks.complete(task)
        let deleted = try f.tasks.deleteForUndo([task])
        let restored = try #require(try f.tasks.restore(deleted).first)
        let completions = try f.context.fetch(FetchDescriptor<Completion>())
        #expect(completions.map(\.taskID) == [restored.id])
        #expect(restored.isCompleted)
    }
}
