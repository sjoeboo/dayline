import DaylineImport
import DaylineModels
import DaylineWire
import Foundation
import SwiftData

/// What a device remembers between syncs (D47): its clock, how far it has read the server's log, and the merged state
/// as of the last sync (which is also the base the next sync diffs against). Kept in a file, not in the store.
public struct ServerSyncState: Codable, Sendable, Equatable {
    /// The account this state belongs to; a different account starts over.
    public var userID: String
    public var clock: HybridClock
    public var cursor: Int64 = 0
    public var replica = Replica()
    public var lastSync: Date?

    public init(userID: String, deviceID: String) {
        self.userID = userID
        clock = HybridClock(node: deviceID)
    }

    /// Never synced with this account: the store's contents are all new to the server.
    public var isFirstSync: Bool { cursor == 0 && replica.entities.isEmpty }
}

/// Syncs the store with a Dayline Server (D47, PROJECT.md §9).
///
/// One `sync()`:
/// 1. Snapshot the store and diff it against the last merged state: those are this device's edits.
/// 2. Pull what the server has that this device hasn't seen, and merge it with those edits (per field, the later
///    stamp wins).
/// 3. Push the edits.
/// 4. Write the result into the store: only what other devices changed, laid over a fresh snapshot, so edits made
///    while the network calls ran aren't lost (the next sync sends them).
@MainActor
public final class ServerSyncEngine {
    public struct Result: Equatable, Sendable {
        public var pushed = 0
        public var pulled = 0
        public var changes = SnapshotApplier.Changes()
    }

    public private(set) var state: ServerSyncState
    /// True while the engine writes other devices' changes into the store, so the app can tell that save from the
    /// user's (and not sync again because of it).
    public private(set) var isApplying = false
    private let context: ModelContext
    private let transport: any SyncTransport
    private let now: () -> Date
    /// The synced preferences as they are now (`DaylineSettings.values()` for the synced keys).
    private let currentSettings: () -> [String: SettingValue]
    private var running: Task<Result, any Error>?

    public static let batchSize = 2000

    public init(
        context: ModelContext, transport: any SyncTransport, state: ServerSyncState, now: @escaping () -> Date,
        settings: @escaping () -> [String: SettingValue]
    ) {
        self.context = context
        self.transport = transport
        self.state = state
        self.now = now
        currentSettings = settings
    }

    /// The store and synced settings as wire entities.
    public func snapshot() throws -> WireSnapshot {
        try WireSnapshot(DaylineExporter.document(from: context, settings: currentSettings(), exportedAt: now()))
    }

    /// Runs one sync. A call while one is running waits for it and then runs again, so nothing saved meanwhile
    /// waits for the next trigger.
    @discardableResult
    public func sync() async throws -> Result {
        if let running { _ = try? await running.value }
        let task = Task { try await syncOnce() }
        running = task
        defer { if running == task { running = nil } }
        return try await task.value
    }

    private func syncOnce() async throws -> Result {
        var result = Result()
        var state = state
        let base = state.replica.snapshot
        let local = try snapshot()
        let isFirstSync = state.isFirstSync
        var edits = ChangeDetector.operations(from: base, to: local, clock: &state.clock, now: now())

        repeat {
            let page = try await transport.pull(after: state.cursor, limit: Self.batchSize)
            state.replica.apply(contentsOf: page.operations)
            for operation in page.operations { state.clock.observe(operation.stamp) }
            state.cursor = page.cursor
            result.pulled += page.operations.count
            if !page.hasMore { break }
        } while true

        if isFirstSync {
            // Everything here looks new on a first sync. Entities without their own `updatedAt` (settings, tags,
            // subtasks) would be stamped "now" and a new device's defaults would overwrite the real values, so for
            // those the server's copy wins and this device only fills in what the server lacks.
            let server = state.replica
            edits.removeAll { operation in
                guard local.entities[operation.entity]?["updatedAt"] == nil,
                    let known = server.entities[operation.entity]
                else { return false }
                return known.deleted != nil || operation.field.map { known.fields[$0] != nil } ?? false
            }
        }
        state.replica.apply(contentsOf: edits)
        for start in stride(from: 0, to: edits.count, by: Self.batchSize) {
            result.pushed += try await transport.push(Array(edits[start..<min(start + Self.batchSize, edits.count)]))
        }

        let merged = state.replica.snapshot
        let remote = SnapshotApplier.Delta(from: local, to: merged)
        if !remote.isEmpty {
            let current = try snapshot()
            isApplying = true
            defer { isApplying = false }
            result.changes = try SnapshotApplier.apply(
                from: current, to: SnapshotApplier.overlay(remote, on: current), in: context)
        }
        state.lastSync = now()
        self.state = state
        return result
    }
}
