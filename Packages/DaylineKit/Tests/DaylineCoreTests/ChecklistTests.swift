import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// Checklist lists (D42): out of the Unscheduled tray and completion history, and reusable with Uncheck All.
@MainActor
struct ChecklistTests {
    @Test func unscheduledLeavesOutChecklists() throws {
        let f = try Fixture()
        let groceries = try f.organization.createList(name: "Groceries", kind: .checklist)
        let errands = try f.organization.createList(name: "Errands")
        try f.tasks.create(title: "milk", list: groceries)
        try f.tasks.create(title: "post office", list: errands)
        try f.tasks.create(title: "inbox idea")
        let titles = Set(try f.context.fetch(TaskQueries.unscheduled()).map(\.title))
        #expect(titles == ["post office", "inbox idea"])
    }

    @Test func checkingOffRecordsNoHistory() throws {
        let f = try Fixture()
        let groceries = try f.organization.createList(name: "Groceries", kind: .checklist)
        let milk = try f.tasks.create(title: "milk", list: groceries)
        let chore = try f.tasks.create(title: "laundry")
        try f.tasks.complete(milk)
        try f.tasks.complete(chore)
        let history = try f.context.fetch(FetchDescriptor<Completion>()).map(\.title)
        #expect(history == ["laundry"])
        #expect(milk.isCompleted)
        #expect(try f.context.fetch(TaskQueries.completed()).map(\.title) == ["laundry"])

        try f.tasks.uncomplete(milk)
        #expect(!milk.isCompleted)
        #expect(try f.context.fetchCount(FetchDescriptor<Completion>()) == 1)
    }

    @Test func uncheckAllReopensOnlyThatList() throws {
        let f = try Fixture()
        let groceries = try f.organization.createList(name: "Groceries", kind: .checklist)
        let milk = try f.tasks.create(title: "milk", list: groceries)
        let eggs = try f.tasks.create(title: "eggs", list: groceries)
        let other = try f.tasks.create(title: "laundry")
        try f.tasks.complete([milk, eggs, other])
        f.clock.advance()

        let reopened = try f.tasks.uncheckAll(in: groceries)
        #expect(Set(reopened.map(\.title)) == ["milk", "eggs"])
        #expect(!milk.isCompleted && !eggs.isCompleted && milk.completedAt == nil)
        #expect(other.isCompleted)
        #expect(try f.tasks.uncheckAll(in: groceries).isEmpty)
    }

    @Test func duplicateKeepsTheKind() throws {
        let f = try Fixture()
        let groceries = try f.organization.createList(name: "Groceries", kind: .checklist)
        let copy = try f.organization.duplicate(groceries, tasks: f.tasks)
        #expect(copy.listKind == .checklist)
    }
}
