import DaylineModels
import Foundation
import SwiftData

@testable import DaylineCore

/// A controllable clock.
@MainActor
final class TestClock {
    var now: Date
    init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) { self.now = now }
    func advance(_ seconds: TimeInterval = 60) { now = now.addingTimeInterval(seconds) }
}

/// An in-memory store with repositories wired to a test clock.
@MainActor
struct Fixture {
    let container: ModelContainer
    let clock: TestClock
    let tasks: TaskRepository
    let organization: OrganizationRepository
    var context: ModelContext { container.mainContext }

    init(
        clock: TestClock = TestClock(),
        recurrence: any RecurrenceAdvancing = ScheduleRecurrenceAdvancer(calendar: calendar("America/New_York")),
        settings: DaylineSettings = DaylineSettings()
    ) throws {
        container = try ModelContainerFactory.inMemory()
        self.clock = clock
        tasks = TaskRepository(
            context: container.mainContext, now: { clock.now }, recurrence: recurrence, settings: { settings })
        organization = OrganizationRepository(context: container.mainContext, now: { clock.now })
    }

    func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    func titles(_ descriptor: FetchDescriptor<TodoTask>) throws -> [String] {
        try context.fetch(descriptor).map(\.title)
    }
}

func instant(_ iso: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: iso)!
}

func calendar(_ identifier: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: identifier)!
    return calendar
}
