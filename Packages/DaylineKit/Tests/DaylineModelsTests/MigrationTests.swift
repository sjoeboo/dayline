import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineModels

/// Schema upgrades on a real on-disk store: data written by an older build is all there after opening with the
/// current schema and the migration plan, and what the new versions add works.
@MainActor
struct MigrationTests {
    private let now = Date(timeIntervalSince1970: 1_796_126_400)

    private func withStoreURL(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dayline-migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "Dayline.store"))
    }

    private func openCurrent(_ url: URL) throws -> ModelContainer {
        let current = Schema(versionedSchema: CurrentSchema.self)
        return try ModelContainer(
            for: current, migrationPlan: DaylineMigrationPlan.self,
            configurations: ModelConfiguration(schema: current, url: url))
    }

    @Test func v1StoreOpensWithCurrentSchema() throws {
        try withStoreURL { url in
            let taskID: UUID
            // Written by "V1" (its own model types, not the current typealiases).
            do {
                let v1 = Schema(versionedSchema: SchemaV1.self)
                let container = try ModelContainer(for: v1, configurations: ModelConfiguration(schema: v1, url: url))
                let list = SchemaV1.TaskList(name: "Chores", now: now)
                container.mainContext.insert(list)
                let task = SchemaV1.TodoTask(title: "Water plants", list: list, now: now)
                task.recurrence = try JSONEncoder().encode(RecurrenceRule.daily)
                container.mainContext.insert(task)
                taskID = task.id
                try container.mainContext.save()
            }

            let container = try openCurrent(url)
            let tasks = try container.mainContext.fetch(FetchDescriptor<TodoTask>())
            #expect(tasks.map(\.title) == ["Water plants"])
            #expect(tasks.first?.id == taskID)
            #expect(tasks.first?.list?.name == "Chores")
            #expect(tasks.first?.list?.listKind == .tasks)
            #expect(tasks.first?.recurrenceRule == .daily)

            container.mainContext.insert(
                Completion(taskID: taskID, title: "Water plants", listID: nil, completedAt: now, wasRepeating: true))
            try container.mainContext.save()
            #expect(try container.mainContext.fetchCount(FetchDescriptor<Completion>()) == 1)
        }
    }

    /// V2 → V3 (D42): existing lists become task lists, completions survive, and the kind can be changed.
    @Test func v2StoreOpensWithCurrentSchema() throws {
        try withStoreURL { url in
            do {
                let v2 = Schema(versionedSchema: SchemaV2.self)
                let container = try ModelContainer(for: v2, configurations: ModelConfiguration(schema: v2, url: url))
                let list = SchemaV1.TaskList(name: "Groceries", now: now)
                container.mainContext.insert(list)
                container.mainContext.insert(SchemaV1.TodoTask(title: "Milk", list: list, now: now))
                container.mainContext.insert(
                    Completion(taskID: nil, title: "Eggs", listID: list.id, completedAt: now, wasRepeating: false))
                try container.mainContext.save()
            }

            let container = try openCurrent(url)
            let list = try #require(try container.mainContext.fetch(FetchDescriptor<TaskList>()).first)
            #expect(list.listKind == .tasks)
            #expect(list.tasks?.map(\.title) == ["Milk"])
            #expect(try container.mainContext.fetchCount(FetchDescriptor<Completion>()) == 1)

            list.listKind = .checklist
            try container.mainContext.save()
            #expect(try container.mainContext.fetch(FetchDescriptor<TaskList>()).first?.isChecklist == true)
        }
    }
}
