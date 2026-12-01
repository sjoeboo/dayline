import DaylineModels
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct OrganizationRepositoryTests {
    @Test func foldersAndListsAppendInOrder() throws {
        let f = try Fixture()
        let home = try f.organization.createFolder(name: "🏠 Home")
        let work = try f.organization.createFolder(name: "💼 Work")
        let a = try f.organization.createList(name: "a", folder: home)
        let b = try f.organization.createList(name: "b", folder: home)
        let loose = try f.organization.createList(name: "loose")

        #expect(work.sortOrder > home.sortOrder)
        #expect(b.sortOrder > a.sortOrder)
        #expect(loose.folder == nil)
        #expect(loose.sortOrder == 0, "ordering is per folder")
        #expect(home.name == "🏠 Home")
    }

    @Test func deletingAFolderKeepsItsLists() throws {
        let f = try Fixture()
        let folder = try f.organization.createFolder(name: "Home")
        let list = try f.organization.createList(name: "Chores", folder: folder)
        try f.tasks.create(title: "sweep", list: list)
        f.clock.advance()

        try f.organization.delete(folder)
        #expect(try f.count(Folder.self) == 0)
        #expect(try f.count(TaskList.self) == 1)
        #expect(list.folder == nil)
        #expect(list.updatedAt == f.clock.now)
        #expect(try f.count(TodoTask.self) == 1)
    }

    @Test func deletingAListCascadesToTasksAndSubtasks() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Errands")
        let task = try f.tasks.create(title: "milk", list: list)
        try f.tasks.addSubtask("2%", to: task)
        try f.tasks.create(title: "inbox survivor")

        try f.organization.delete(list)
        #expect(try f.count(TaskList.self) == 0)
        #expect(try f.titles(FetchDescriptor<TodoTask>()) == ["inbox survivor"])
        #expect(try f.count(Subtask.self) == 0)
    }

    @Test func moveListBetweenFolders() throws {
        let f = try Fixture()
        let home = try f.organization.createFolder(name: "Home")
        let work = try f.organization.createFolder(name: "Work")
        try f.organization.createList(name: "existing", folder: work)
        let list = try f.organization.createList(name: "x", folder: home)
        f.clock.advance()

        try f.organization.move(list, to: work)
        #expect(list.folder === work)
        #expect(list.sortOrder == 1)
        #expect(list.updatedAt == f.clock.now)
        #expect(home.lists?.isEmpty ?? true)

        try f.organization.move(list, to: nil)
        #expect(list.folder == nil)
    }

    @Test func reorderFolders() throws {
        let f = try Fixture()
        let a = try f.organization.createFolder(name: "a")
        let b = try f.organization.createFolder(name: "b")
        let c = try f.organization.createFolder(name: "c")
        try f.organization.reorder(c, to: 0, in: [a, b, c])
        let names = try f.context.fetch(FetchDescriptor<Folder>(sortBy: [SortDescriptor(\.sortOrder)])).map(\.name)
        #expect(names == ["c", "a", "b"])
    }

    @Test func tagsAreFoundOrCreatedByNormalizedName() throws {
        let f = try Fixture()
        let work = try f.organization.tag(named: "@Work")
        #expect(work.name == "Work")
        #expect(try f.organization.tag(named: " work ") === work)
        #expect(try f.organization.tag(named: "WORK") === work)
        let party = try f.organization.tag(named: "@🎉")
        #expect(party.name == "🎉")
        #expect(party.sortOrder > work.sortOrder)
        #expect(try f.count(DaylineModels.Tag.self) == 2)
    }

    @Test func deletingATagKeepsItsTasks() throws {
        let f = try Fixture()
        let tag = try f.organization.tag(named: "urgent")
        let task = try f.tasks.create(title: "x", tags: [tag])
        f.clock.advance()

        try f.organization.delete(tag)
        #expect(try f.count(DaylineModels.Tag.self) == 0)
        #expect(task.tags?.isEmpty ?? true)
        #expect(task.updatedAt == f.clock.now)
    }

    @Test(arguments: [("@work", "work"), ("  @@🎉 ", "🎉"), ("deep work", "deep work"), ("@", "")])
    func normalizesTagNames(_ raw: String, _ expected: String) {
        #expect(OrganizationRepository.normalizedTagName(raw) == expected)
    }
}
