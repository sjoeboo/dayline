import DaylineModels
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

@MainActor
struct SpotlightIndexTests {
    @Test func diffIndexesNewAndChangedAndRemovesMissing() {
        let diff = IndexDiff(
            old: ["a": "1", "b": "1", "c": "1"],
            new: ["a": "1", "b": "2", "d": "1"])
        #expect(diff.upsert == ["b", "d"])
        #expect(diff.remove == ["c"])
        #expect(!diff.isEmpty)
        #expect(IndexDiff(old: ["a": "1"], new: ["a": "1"]).isEmpty)
    }

    @Test func refreshAllReindexesEverythingCurrent() {
        let diff = IndexDiff(old: ["a": "1", "c": "1"], new: ["a": "1", "b": "1"], refreshAll: true)
        #expect(diff.upsert == ["a", "b"])
        #expect(diff.remove == ["c"])
    }

    @Test func taskSignatureFollowsWhatSpotlightShows() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Home")
        let task = try f.tasks.create(title: "Call mom", list: list)
        var last = SpotlightIndex.signature(of: task)

        func changed(_ change: () throws -> Void) rethrows -> Bool {
            try change()
            let now = SpotlightIndex.signature(of: task)
            defer { last = now }
            return now != last
        }

        #expect(try changed { try f.tasks.schedule([task], on: LocalDay("2026-12-02")!) })
        #expect(try changed { try f.tasks.setPriority([task], to: .high) })
        #expect(try changed { try f.tasks.setTag(f.organization.tag(named: "family"), on: [task], present: true) })
        #expect(changed { list.name = "House" }, "renaming the list re-indexes its tasks")
        #expect(try changed { try f.tasks.move(task, to: nil) })
        #expect(changed({ task.updatedAt = .distantFuture }) == false, "bookkeeping alone doesn't")
    }
}
