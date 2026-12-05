import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineWire

private let t0 = Date(timeIntervalSince1970: 1_780_000_000)

private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

/// Deterministic random numbers, so a failing shuffle reproduces.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct HybridClockTests {
    @Test func stampsIncreaseWhenTheWallClockGoesBackwards() {
        var clock = HybridClock(node: "a")
        let first = clock.next(physical: at(10))
        let second = clock.next(physical: at(5))
        let third = clock.next(physical: at(10))
        #expect(first < second && second < third)
        #expect(second.millis == first.millis && second.counter == 1)
    }

    @Test func aStampAfterObservingComesAfterTheObservedOne() {
        var clock = HybridClock(node: "a")
        let remote = HLC(millis: ExportDate.milliseconds(at(100)), counter: 3, node: "b")
        clock.observe(remote)
        #expect(clock.next(physical: at(1)) > remote)
    }

    @Test func stringFormSortsLikeStampsAndRoundTrips() throws {
        let stamps = [
            HLC(millis: 5, counter: 2, node: "b"), HLC(millis: 5, counter: 10, node: "a"),
            HLC(millis: 1_780_000_000_000, counter: 0, node: "a-1"),
        ]
        #expect(stamps.sorted() == stamps.sorted { $0.description < $1.description })
        for stamp in stamps { #expect(HLC(stamp.description) == stamp) }
        let data = try JSONEncoder().encode(stamps)
        #expect(try JSONDecoder().decode([HLC].self, from: data) == stamps)
    }
}

@Suite struct ReplicaTests {
    let task = EntityKey(.task, UUID())

    @Test func laterStampWinsPerField() {
        var replica = Replica()
        let a = HLC(millis: 1, counter: 0, node: "a")
        let b = HLC(millis: 2, counter: 0, node: "b")
        replica.apply(.set(task, "title", .string("new"), at: b))
        replica.apply(.set(task, "title", .string("old"), at: a))
        replica.apply(.set(task, "notes", .string("n"), at: a))
        #expect(replica.snapshot.entities[task] == ["title": .string("new"), "notes": .string("n")])
    }

    @Test func deleteIsFinalWhateverTheOrder() {
        let set = SyncOperation.set(task, "title", .string("x"), at: HLC(millis: 9, counter: 0, node: "a"))
        let delete = SyncOperation.delete(task, at: HLC(millis: 1, counter: 0, node: "b"))
        var first = Replica()
        first.apply(contentsOf: [set, delete])
        var second = Replica()
        second.apply(contentsOf: [delete, set])
        #expect(first == second)
        #expect(first.snapshot.entities[task] == nil)
    }

    @Test func applyingAgainChangesNothing() {
        var replica = Replica()
        let op = SyncOperation.set(task, "title", .string("x"), at: HLC(millis: 1, counter: 0, node: "a"))
        let first = replica.apply(op)
        let again = replica.apply(op)
        #expect(first && !again)
    }

    /// The convergence property: random operations from three devices, merged in any order with repeats, always
    /// give the same replica.
    @Test(arguments: 0..<20)
    func anyOrderConverges(seed: UInt64) {
        var rng = SplitMix64(state: seed)
        let keys = (0..<4).map { _ in EntityKey(.task, UUID()) }
        let fields = ["title", "notes", "priority"]
        var clocks = ["a", "b", "c"].map { HybridClock(node: $0) }
        var operations: [SyncOperation] = []
        for _ in 0..<60 {
            let device = Int.random(in: 0..<3, using: &rng)
            let stamp = clocks[device].next(physical: at(Double.random(in: 0..<50, using: &rng)))
            let key = keys.randomElement(using: &rng)!
            if Int.random(in: 0..<15, using: &rng) == 0 {
                operations.append(.delete(key, at: stamp))
            } else {
                let value: JSONValue = .int(Int64.random(in: 0..<5, using: &rng))
                operations.append(.set(key, fields.randomElement(using: &rng)!, value, at: stamp))
            }
        }
        var reference = Replica()
        reference.apply(contentsOf: operations)
        for _ in 0..<10 {
            var shuffled = (operations + operations.prefix(10)).shuffled(using: &rng)
            shuffled.shuffle(using: &rng)
            var replica = Replica()
            replica.apply(contentsOf: shuffled)
            #expect(replica == reference)
        }
    }
}

@Suite struct SnapshotTests {
    static let folderID = UUID()
    static let listID = UUID()
    static let tagID = UUID()
    static let taskID = UUID()

    /// Built once, so every copy shares its ids.
    static let fixture = makeSample()
    static func sample() -> DaylineExport { fixture }

    private static func makeSample() -> DaylineExport {
        DaylineExport(
            exportedAt: t0,
            folders: [FolderRecord(id: folderID, name: "Home", sortOrder: 1, createdAt: t0, updatedAt: t0)],
            lists: [
                ListRecord(
                    id: listID, name: "Errands", colorHex: "#FF0000", folderID: folderID, sortOrder: 1.5,
                    kind: "checklist", createdAt: t0, updatedAt: t0)
            ],
            tags: [TagRecord(id: tagID, name: "phone", sortOrder: 1)],
            tasks: [
                TaskRecord(
                    id: taskID, title: "Call mom", notes: "**soon**", priority: 2, dueDay: "2026-12-06",
                    dueMinute: 17 * 60, durationMinutes: 30, reminderOffsets: [0, 15],
                    recurrence: RecurrencePreset.weekly.rule(for: LocalDay(year: 2026, month: 12, day: 6)!),
                    listID: listID, tagIDs: [tagID],
                    subtasks: [
                        SubtaskRecord(id: UUID(), title: "Find number", isCompleted: true, sortOrder: 1),
                        SubtaskRecord(id: UUID(), title: "Dial", sortOrder: 2),
                    ], sortOrder: 1, createdAt: t0, updatedAt: at(60)),
                TaskRecord(id: UUID(), title: "Inbox thing", sortOrder: 2, createdAt: t0, updatedAt: t0),
            ],
            dismissedEvents: [
                DismissedEventRecord(id: UUID(), eventExternalID: "ev1", occurrenceDay: "2026-12-05", dismissedAt: t0)
            ],
            completions: [CompletionRecord(id: UUID(), taskID: taskID, title: "Call mom", completedAt: t0)],
            settings: ["rolloverHour": .int(4), "weekStartsOn": .string("monday"), "showCompleted": .bool(true)])
    }

    @Test func exportRoundTripsThroughSnapshot() throws {
        let export = Self.sample()
        let snapshot = try WireSnapshot(export)
        #expect(snapshot.export(exportedAt: t0) == export)
        #expect(snapshot.entities.keys.filter { $0.kind == .subtask }.count == 2)
        #expect(snapshot.entities[EntityKey(.setting, "rolloverHour")] == ["value": .int(4)])
    }

    @Test func danglingReferencesAreRepaired() throws {
        var snapshot = try WireSnapshot(Self.sample())
        snapshot.entities[EntityKey(.list, Self.listID)] = nil
        snapshot.entities[EntityKey(.tag, Self.tagID)] = nil
        snapshot.entities[EntityKey(.task, Self.taskID)] = nil
        let export = snapshot.export(exportedAt: t0)
        #expect(export.tasks.count == 1)
        #expect(export.tasks.allSatisfy { $0.listID == nil && $0.tagIDs.isEmpty })
        // The deleted task's subtasks don't come back on another task.
        #expect(export.tasks.allSatisfy { $0.subtasks.isEmpty })
    }

    @Test func detectedChangesReplayToTheNewState() throws {
        let before = try WireSnapshot(Self.sample())
        var edited = Self.sample()
        edited.tasks[0].title = "Call Mom"
        edited.tasks[0].dueMinute = nil
        edited.tasks[0].durationMinutes = nil
        edited.tasks[0].subtasks.removeFirst()
        edited.tasks[0].updatedAt = at(120)
        edited.tasks.remove(at: 1)
        edited.tags.append(TagRecord(id: UUID(), name: "errand", sortOrder: 2))
        edited.settings["rolloverHour"] = nil
        let after = try WireSnapshot(edited)

        var clock = HybridClock(node: "phone")
        var replica = Replica()
        replica.apply(contentsOf: ChangeDetector.operations(from: WireSnapshot(), to: before, clock: &clock, now: t0))
        let changes = ChangeDetector.operations(from: before, to: after, clock: &clock, now: at(200))
        replica.apply(contentsOf: changes)

        #expect(replica.snapshot == after)
        #expect(replica.snapshot.export(exportedAt: t0) == edited)
        // Only what changed: title, dueMinute, durationMinutes, updatedAt; a subtask, a task and a setting deleted;
        // a tag's two fields.
        #expect(changes.count == 4 + 3 + 2)
        let none = ChangeDetector.operations(from: after, to: after, clock: &clock, now: at(300))
        #expect(none.isEmpty)
    }

    /// Two devices edit one task offline. Different fields both survive; for the same field the later edit wins,
    /// even when it syncs first.
    @Test func concurrentEditsMergePerField() throws {
        let base = try WireSnapshot(Self.sample())
        var phone = HybridClock(node: "phone")
        var mac = HybridClock(node: "mac")
        var server = Replica()
        server.apply(contentsOf: ChangeDetector.operations(from: WireSnapshot(), to: base, clock: &phone, now: t0))
        mac.observe(phone.latest!)

        var onMac = Self.sample()
        onMac.tasks[0].title = "Mac title"
        onMac.tasks[0].priority = 3
        onMac.tasks[0].updatedAt = at(1000)
        var onPhone = Self.sample()
        onPhone.tasks[0].title = "Phone title"
        onPhone.tasks[0].notes = "phone notes"
        onPhone.tasks[0].updatedAt = at(2000)

        let phoneSnapshot = try WireSnapshot(onPhone)
        let phoneOps = ChangeDetector.operations(from: base, to: phoneSnapshot, clock: &phone, now: at(3000))
        let macOps = ChangeDetector.operations(from: base, to: try WireSnapshot(onMac), clock: &mac, now: at(4000))
        server.apply(contentsOf: phoneOps)
        server.apply(contentsOf: macOps)

        let merged = server.snapshot.export(exportedAt: t0).tasks[0]
        #expect(merged.title == "Phone title")
        #expect(merged.notes == "phone notes")
        #expect(merged.priority == 3)
    }

    @Test func wholeNumberDoublesHaveOneSpelling() throws {
        #expect(try JSONValue(encoding: 2.0) == .int(2))
        #expect(try JSONValue(encoding: 2.5) == .double(2.5))
        let decoded = try JSONValue.int(2).decode(as: Double.self)
        #expect(decoded == 2.0)
    }
}
