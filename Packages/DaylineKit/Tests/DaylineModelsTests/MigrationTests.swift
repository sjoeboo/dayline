import Foundation
import SwiftData
import Testing

@testable import DaylineModels

/// The V1 → V2 upgrade (D36) on a real on-disk store: data written by a V1 build is all there after opening with the
/// current schema and the migration plan, and the new entity works.
@MainActor
struct MigrationTests {
    @Test func v1StoreOpensWithV2() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dayline-migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Dayline.store")
        let now = Date(timeIntervalSince1970: 1_796_126_400)
        let taskID: UUID

        // Written by "V1".
        do {
            let v1 = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(for: v1, configurations: ModelConfiguration(schema: v1, url: url))
            let list = TaskList(name: "Chores", now: now)
            container.mainContext.insert(list)
            let task = TodoTask(title: "Water plants", list: list, now: now)
            task.recurrenceRule = .daily
            container.mainContext.insert(task)
            taskID = task.id
            try container.mainContext.save()
        }

        // Opened by the current build.
        let current = Schema(versionedSchema: CurrentSchema.self)
        let container = try ModelContainer(
            for: current, migrationPlan: DaylineMigrationPlan.self,
            configurations: ModelConfiguration(schema: current, url: url))
        let tasks = try container.mainContext.fetch(FetchDescriptor<TodoTask>())
        #expect(tasks.map(\.title) == ["Water plants"])
        #expect(tasks.first?.id == taskID)
        #expect(tasks.first?.list?.name == "Chores")
        #expect(tasks.first?.recurrenceRule == .daily)

        container.mainContext.insert(
            Completion(taskID: taskID, title: "Water plants", listID: nil, completedAt: now, wasRepeating: true))
        try container.mainContext.save()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Completion>()) == 1)
    }
}
