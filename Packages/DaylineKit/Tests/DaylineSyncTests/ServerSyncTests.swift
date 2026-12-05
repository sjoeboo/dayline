import DaylineCore
import DaylineImport
import DaylineModels
import DaylineWire
import Foundation
import SwiftData
import Testing

@testable import DaylineSync

private let t0 = Date(timeIntervalSince1970: 1_780_000_000)

/// The server's op log, in memory: append-only, idempotent, paged by sequence number.
actor FakeServer: SyncTransport {
    private var log: [SyncOperation] = []
    private var seen: Set<SyncOperation> = []
    /// Runs (on the main actor) at the start of every pull: lets a test edit the store mid-sync.
    var onPull: (@MainActor @Sendable () -> Void)?

    func setOnPull(_ hook: (@MainActor @Sendable () -> Void)?) { onPull = hook }

    func push(_ operations: [SyncOperation]) async throws -> Int {
        var accepted = 0
        for operation in operations where seen.insert(operation).inserted {
            log.append(operation)
            accepted += 1
        }
        return accepted
    }

    func pull(after cursor: Int64, limit: Int) async throws -> PullPage {
        if let onPull { await onPull() }
        let start = Int(cursor)
        let page = Array(log.dropFirst(start).prefix(limit))
        return PullPage(operations: page, cursor: Int64(start + page.count), hasMore: start + page.count < log.count)
    }
}

/// One device: its own store, settings and engine.
@MainActor
final class Device {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    var settings: [String: SettingValue] = [:]
    var clock: Date = t0
    private(set) var engine: ServerSyncEngine!

    init(_ name: String, server: FakeServer) throws {
        container = try ModelContainerFactory.inMemory()
        engine = ServerSyncEngine(
            context: container.mainContext, transport: server, state: ServerSyncState(userID: "u", deviceID: name),
            now: { [unowned self] in clock }, settings: { [unowned self] in settings })
    }

    @discardableResult
    func sync() async throws -> ServerSyncEngine.Result {
        let result = try await engine.sync()
        for (key, value) in result.changes.settings { settings[key] = value }
        return result
    }

    func tasks() throws -> [TodoTask] {
        try context.fetch(FetchDescriptor<TodoTask>(sortBy: [SortDescriptor(\.sortOrder)]))
    }

    func task(_ id: UUID) throws -> TodoTask? {
        try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first
    }

    /// Edits like the repositories do: change, stamp `updatedAt`, save.
    func edit(_ task: TodoTask, at seconds: Double, _ change: (TodoTask) -> Void) throws {
        clock = t0.addingTimeInterval(seconds)
        change(task)
        task.updatedAt = clock
        try context.save()
    }
}

@MainActor
@Suite struct ServerSyncTests {
    let server = FakeServer()

    /// A list, a tag and a task with subtasks on device A.
    func seed(_ device: Device) throws -> UUID {
        let organization = OrganizationRepository(context: device.context, now: { t0 })
        let list = try organization.createList(name: "Errands")
        let tag = try organization.tag(named: "phone")
        let task = TodoTask(title: "Call mom", list: list, sortOrder: 1, now: t0)
        device.context.insert(task)
        task.tags = [tag]
        task.dueDay = "2026-12-06"
        for (index, title) in ["Find number", "Dial"].enumerated() {
            let subtask = Subtask(title: title, sortOrder: Double(index))
            device.context.insert(subtask)
            subtask.task = task
        }
        try device.context.save()
        return task.id
    }

    @Test func aNewDeviceGetsEverything() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        a.settings = ["rolloverHour": .int(4)]
        let pushed = try await a.sync()
        #expect(pushed.pushed > 0)
        let pulled = try await b.sync()
        #expect(pulled.changes.entities.contains(EntityKey(.task, id)))

        let task = try #require(try b.task(id))
        #expect(task.title == "Call mom")
        #expect(task.list?.name == "Errands")
        #expect(task.tags?.map(\.name) == ["phone"])
        #expect(task.orderedSubtasks.map(\.title) == ["Find number", "Dial"])
        #expect(b.settings["rolloverHour"] == .int(4))
        // Nothing left to send either way.
        #expect(try await a.sync().pushed == 0)
        #expect(try await b.sync().pushed == 0)
    }

    @Test func offlineEditsToDifferentFieldsBothSurvive() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()

        try a.edit(try #require(try a.task(id)), at: 100) { $0.title = "Call Mom" }
        try b.edit(try #require(try b.task(id)), at: 200) { $0.priority = 3 }
        try await a.sync()
        try await b.sync()
        try await a.sync()

        for device in [a, b] {
            let task = try #require(try device.task(id))
            #expect(task.title == "Call Mom")
            #expect(task.priority == 3)
        }
    }

    @Test func theLaterEditWinsTheSameFieldEvenIfItSyncsFirst() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()

        try a.edit(try #require(try a.task(id)), at: 300) { $0.title = "Later" }
        try b.edit(try #require(try b.task(id)), at: 100) { $0.title = "Earlier" }
        try await a.sync()
        try await b.sync()
        try await a.sync()
        #expect(try a.task(id)?.title == "Later")
        #expect(try b.task(id)?.title == "Later")
    }

    @Test func deletesPropagateAndStayDeleted() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()

        a.context.delete(try #require(try a.task(id)))
        try a.context.save()
        // B edits it offline, after the delete.
        try b.edit(try #require(try b.task(id)), at: 500) { $0.notesMarkdown = "too late" }
        try await a.sync()
        try await b.sync()
        try await a.sync()
        #expect(try a.task(id) == nil)
        #expect(try b.task(id) == nil)
        #expect(try b.context.fetch(FetchDescriptor<Subtask>()).isEmpty)
    }

    @Test func updatesKeepModelIdentity() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()
        let before = try #require(try b.task(id)).persistentModelID
        let subtaskIDs = try #require(try b.task(id)).orderedSubtasks.map(\.persistentModelID)

        try a.edit(try #require(try a.task(id)), at: 100) { $0.orderedSubtasks[0].isCompleted = true }
        try await a.sync()
        try await b.sync()
        let task = try #require(try b.task(id))
        #expect(task.persistentModelID == before)
        #expect(task.orderedSubtasks.map(\.persistentModelID) == subtaskIDs)
        #expect(task.orderedSubtasks[0].isCompleted)
    }

    /// An edit made while the sync's network calls run isn't overwritten, and goes out next time.
    @Test func editsDuringASyncSurvive() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()
        try b.edit(try #require(try b.task(id)), at: 100) { $0.priority = 2 }
        try await b.sync()

        await server.setOnPull { [a] in
            try? a.edit(try! #require(try a.task(id)), at: 200) { $0.title = "Typed mid-sync" }
        }
        try await a.sync()
        await server.setOnPull(nil)
        let task = try #require(try a.task(id))
        #expect(task.title == "Typed mid-sync")
        #expect(task.priority == 2)

        try await a.sync()
        try await b.sync()
        #expect(try b.task(id)?.title == "Typed mid-sync")
    }

    /// A new device's default settings don't overwrite the ones already on the server.
    @Test func aNewDeviceDoesNotOverwriteSettings() async throws {
        let a = try Device("a", server: server)
        a.settings = ["rolloverHour": .int(4), "weekStart": .string("monday")]
        try await a.sync()
        let b = try Device("b", server: server)
        b.clock = t0.addingTimeInterval(10_000)
        b.settings = ["rolloverHour": .int(0), "weekStart": .string("sunday"), "onlyOnB": .bool(true)]
        try await b.sync()
        try await a.sync()
        #expect(b.settings["rolloverHour"] == .int(4))
        #expect(b.settings["weekStart"] == .string("monday"))
        #expect(a.settings["onlyOnB"] == .bool(true))
        // After the first sync, changes win normally.
        b.settings["rolloverHour"] = .int(6)
        try await b.sync()
        try await a.sync()
        #expect(a.settings["rolloverHour"] == .int(6))
    }

    @Test func listDeletedWhileAnotherDeviceAddsToItLandsInTheInbox() async throws {
        let a = try Device("a", server: server)
        let b = try Device("b", server: server)
        let id = try seed(a)
        try await a.sync()
        try await b.sync()
        let list = try #require(try a.task(id)?.list)
        // A deletes the list (and, by cascade, its task); B adds a new task to it, offline.
        a.context.delete(list)
        try a.context.save()
        let bList = try #require(try b.task(id)?.list)
        let added = TodoTask(title: "Added on B", list: bList, sortOrder: 5, now: t0)
        b.context.insert(added)
        try b.context.save()
        try await a.sync()
        try await b.sync()
        try await a.sync()
        for device in [a, b] {
            let survivor = try #require(try device.task(added.id))
            #expect(survivor.list == nil)
            #expect(try device.task(id) == nil)
        }
    }
}

@Suite struct ServerAddressTests {
    @Test(
        arguments: [
            ("dayline.example.com", "https://dayline.example.com", nil),
            ("https://dayline.example.com/", "https://dayline.example.com", nil),
            ("https://example.com/dayline/invite/abc123", "https://example.com/dayline", "abc123"),
            ("http://localhost:8080", "http://localhost:8080", nil),
            ("http://192.168.1.20:8080/invite/x", "http://192.168.1.20:8080", "x"),
        ] as [(String, String, String?)])
    func parsesAddressesAndInviteLinks(input: String, url: String, invite: String?) throws {
        let parsed = try ServerClient.parse(input)
        #expect(parsed.baseURL.absoluteString == url)
        #expect(parsed.inviteCode == invite)
    }

    @Test func plainHTTPIsOnlyForLocalAddresses() {
        #expect(throws: ServerError.insecureAddress) { try ServerClient.parse("http://dayline.example.com") }
        #expect(throws: ServerError.invalidAddress) { try ServerClient.parse("ftp://x") }
    }
}
