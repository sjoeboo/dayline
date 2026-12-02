import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineModels

@MainActor
struct TodoTaskAccessorTests {
    let container: ModelContainer
    let task: TodoTask

    init() throws {
        container = try ModelContainer(
            for: Schema(versionedSchema: CurrentSchema.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        task = TodoTask(title: "t", now: Date(timeIntervalSince1970: 0))
        container.mainContext.insert(task)
    }

    @Test func reminderOffsetsRoundTripThroughData() {
        #expect(task.reminderOffsets == [])
        #expect(task.reminderOffsetsData == nil)
        task.reminderOffsets = [0, 15, 1440]
        #expect(task.reminderOffsets == [0, 15, 1440])
        #expect(String(decoding: task.reminderOffsetsData!, as: UTF8.self) == "[0,15,1440]")
        task.reminderOffsets = []
        #expect(task.reminderOffsetsData == nil)
    }

    @Test func recurrenceRuleRoundTrips() {
        #expect(!task.isRepeating)
        task.recurrenceRule = RecurrenceRule.daily
        #expect(task.isRepeating)
        #expect(task.recurrenceRule == RecurrenceRule.daily)
        task.recurrenceRule = nil
        #expect(task.recurrence == nil)
    }

    @Test func dueAccessorsMapToFloatingStorage() {
        task.dueLocalDay = LocalDay("2026-12-01")
        task.dueTime = TimeOfDay(hour: 6)
        #expect(task.dueDay == "2026-12-01")
        #expect(task.dueMinute == 360)
        task.dueDay = "garbage"
        #expect(task.dueLocalDay == nil)
    }

    @Test func priorityLevel() {
        #expect(task.priorityLevel == .none)
        task.priorityLevel = .high
        #expect(task.priority == 3)
        task.priority = 42
        #expect(task.priorityLevel == .none)
    }

    @Test func timestampsComeFromTheInjectedClock() {
        #expect(task.createdAt == Date(timeIntervalSince1970: 0))
        #expect(task.updatedAt == Date(timeIntervalSince1970: 0))
    }
}
