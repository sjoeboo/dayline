import DaylineModels
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// Duplicates as CloudKit would leave them after two devices created "the same" thing offline (D28).
@MainActor
struct DedupeServiceTests {
    func dedupe(_ f: Fixture) throws -> DedupeService.Report {
        try DedupeService(context: f.context, now: { f.clock.now }).run()
    }

    /// Inserts a list directly, as a sync import would (no repository rules).
    func importedList(_ name: String, folder: Folder? = nil, createdAt: Date, in f: Fixture) -> TaskList {
        let list = TaskList(name: name, folder: folder, sortOrder: 1, now: createdAt)
        f.context.insert(list)
        return list
    }

    @Test func mergesListsWithTheSameNameInTheSameFolder() throws {
        let f = try Fixture()
        let older = importedList("Groceries", createdAt: Date(timeIntervalSince1970: 100), in: f)
        let newer = importedList("groceries ", createdAt: Date(timeIntervalSince1970: 200), in: f)
        newer.colorHex = "green"
        let a = try f.tasks.create(title: "milk", list: older)
        let b = try f.tasks.create(title: "eggs", list: newer)
        try f.context.save()

        let report = try dedupe(f)
        #expect(report.lists == 1)
        let lists = try f.context.fetch(FetchDescriptor<TaskList>())
        #expect(lists.map(\.id) == [older.id], "the oldest survives")
        #expect(older.colorHex == "green", "a missing color is taken from the duplicate")
        #expect(Set((older.tasks ?? []).map(\.id)) == [a.id, b.id], "tasks are re-pointed, not cascaded away")
        #expect(try f.count(TodoTask.self) == 2)
    }

    @Test func keepsSameNamedListsInDifferentFolders() throws {
        let f = try Fixture()
        let home = try f.organization.createFolder(name: "Home")
        let work = try f.organization.createFolder(name: "Work")
        _ = importedList("Inbox stuff", folder: home, createdAt: .distantPast, in: f)
        _ = importedList("Inbox stuff", folder: work, createdAt: .distantPast, in: f)
        _ = importedList("Inbox stuff", createdAt: .distantPast, in: f)
        #expect(try dedupe(f).lists == 0)
        #expect(try f.count(TaskList.self) == 3)
    }

    @Test func mergesFoldersThenTheirLists() throws {
        let f = try Fixture()
        let first = Folder(name: "📁 Personal", now: Date(timeIntervalSince1970: 10))
        let second = Folder(name: "📁 personal", now: Date(timeIntervalSince1970: 20))
        f.context.insert(first)
        f.context.insert(second)
        let a = importedList("Home", folder: first, createdAt: Date(timeIntervalSince1970: 30), in: f)
        let b = importedList("Home", folder: second, createdAt: Date(timeIntervalSince1970: 40), in: f)
        let c = importedList("Trips", folder: second, createdAt: Date(timeIntervalSince1970: 50), in: f)
        try f.context.save()

        let report = try dedupe(f)
        #expect(report.folders == 1)
        #expect(report.lists == 1, "once the folders merge, the two Home lists are duplicates too")
        #expect(try f.context.fetch(FetchDescriptor<Folder>()).map(\.id) == [first.id])
        #expect(Set((first.lists ?? []).map(\.id)) == [a.id, c.id])
        #expect(b.modelContext == nil || b.isDeleted)
    }

    @Test func mergesTagsAndRepointsTasksWithoutDoubling() throws {
        let f = try Fixture()
        let one = DaylineModels.Tag(name: "Work")
        let two = DaylineModels.Tag(name: "work")
        f.context.insert(one)
        f.context.insert(two)
        let both = try f.tasks.create(title: "both", tags: [one, two])
        let onlyTwo = try f.tasks.create(title: "two", tags: [two])
        try f.context.save()
        let survivorID = min(one.id.uuidString, two.id.uuidString)

        #expect(try dedupe(f).tags == 1)
        let tags = try f.context.fetch(FetchDescriptor<DaylineModels.Tag>())
        #expect(tags.map(\.id.uuidString) == [survivorID], "the smallest UUID survives on every device")
        #expect(both.tags?.count == 1)
        #expect(onlyTwo.tags?.map(\.id.uuidString) == [survivorID])
    }

    @Test func mergesDismissedEventsKeepingTheFirstDismissal() throws {
        let f = try Fixture()
        for seconds in [300.0, 100, 200] {
            f.context.insert(
                DismissedEvent(
                    eventExternalID: "abc", occurrenceDay: "2026-12-01",
                    dismissedAt: Date(timeIntervalSince1970: seconds)))
        }
        f.context.insert(
            DismissedEvent(eventExternalID: "abc", occurrenceDay: "2026-12-08", dismissedAt: .distantPast))
        try f.context.save()

        #expect(try dedupe(f).dismissedEvents == 2)
        let left = try f.context.fetch(FetchDescriptor<DismissedEvent>(sortBy: [SortDescriptor(\.occurrenceDay)]))
        #expect(left.map(\.occurrenceDay) == ["2026-12-01", "2026-12-08"])
        #expect(left.first?.dismissedAt == Date(timeIntervalSince1970: 100))
    }

    @Test func isIdempotentAndQuietWithoutDuplicates() throws {
        let f = try Fixture()
        try f.organization.createList(name: "A")
        try f.organization.createList(name: "B")
        _ = try f.organization.tag(named: "x")
        #expect(try dedupe(f) == DedupeService.Report())
        _ = importedList("a", createdAt: .now, in: f)
        try f.context.save()
        #expect(try dedupe(f).lists == 1)
        #expect(try dedupe(f).total == 0)
    }

    @Test func emojiNamesMergeOnlyWithTheSameEmoji() throws {
        let f = try Fixture()
        _ = importedList("🏠 Home", createdAt: .distantPast, in: f)
        _ = importedList("🏠 home", createdAt: .now, in: f)
        _ = importedList("🏡 Home", createdAt: .now, in: f)
        try f.context.save()
        #expect(try dedupe(f).lists == 1)
        #expect(try f.count(TaskList.self) == 2)
    }
}

struct SyncStatusTests {
    let t0 = Date(timeIntervalSince1970: 1000)

    @Test func importAndExportUpdateTheLastSync() {
        var status = SyncStatus(enabled: true)
        status.accountChanged(.available)
        status.started(.import)
        #expect(status.state == .syncing)
        status.started(.export)
        status.ended(.import, at: t0, error: nil)
        #expect(status.state == .syncing, "export still running")
        status.ended(.export, at: t0.addingTimeInterval(5), error: nil)
        #expect(status.state == .idle)
        #expect(status.lastImport == t0)
        #expect(status.lastSync == t0.addingTimeInterval(5))
    }

    @Test func errorsStickUntilTheNextSuccess() {
        var status = SyncStatus(enabled: true)
        status.started(.export)
        status.ended(.export, at: t0, error: "Quota exceeded")
        #expect(status.state == .error)
        #expect(status.lastError == "Quota exceeded")
        #expect(status.lastExport == nil)
        status.started(.export)
        status.ended(.export, at: t0, error: nil)
        #expect(status.state == .idle)
        #expect(status.lastError == nil)
    }

    @Test func noAccountWinsUntilSignedIn() {
        var status = SyncStatus(enabled: true)
        status.accountChanged(.noAccount)
        #expect(status.state == .noAccount)
        status.started(.import)
        #expect(status.state == .noAccount, "events don't override a missing account")
        status.accountChanged(.available)
        #expect(status.state == .idle)
    }

    @Test func aServerAccountSignsOutAndBackIn() {
        var status = SyncStatus(enabled: true, lastSync: t0)
        #expect(status.lastSync == t0)
        status.started(.import)
        status.needsSignIn("Signed out")
        #expect(status.state == .noAccount && status.lastError == "Signed out")
        status.started(.import)
        #expect(status.state == .noAccount)
        status.signedIn()
        #expect(status.state == .idle && status.lastError == nil)
    }

    @Test func disabledIgnoresEverything() {
        var status = SyncStatus(enabled: false)
        status.accountChanged(.noAccount)
        status.started(.import)
        status.ended(.import, at: t0, error: "x")
        #expect(status.state == .disabled)
        #expect(status.lastSync == nil)
    }
}

struct SyncedSettingsTests {
    @Test func syncedKeysWriteThroughDeviceKeysStayLocal() {
        let local = InMemoryKeyValueStore()
        let cloud = InMemoryKeyValueStore()
        let store = SyncedSettingsStore(local: local, cloud: cloud)
        store.set(6, forKey: SettingsKey.dayEndsAtHour)
        store.set(false, forKey: SettingsKey.iCloudSyncEnabled)
        #expect(cloud.object(forKey: SettingsKey.dayEndsAtHour) as? Int == 6)
        #expect(cloud.object(forKey: SettingsKey.iCloudSyncEnabled) == nil)
        #expect(store.object(forKey: SettingsKey.iCloudSyncEnabled) as? Bool == false)
    }

    @Test func pullCopiesChangedSyncedValuesOnly() {
        let local = InMemoryKeyValueStore([SettingsKey.appearance: "light", SettingsKey.dayEndsAtHour: 4])
        let cloud = InMemoryKeyValueStore([
            SettingsKey.appearance: "dark", SettingsKey.dayEndsAtHour: 4, SettingsKey.iCloudSyncEnabled: false,
        ])
        let store = SyncedSettingsStore(local: local, cloud: cloud)
        #expect(store.pullFromCloud() == [SettingsKey.appearance])
        #expect(local.object(forKey: SettingsKey.appearance) as? String == "dark")
        #expect(local.object(forKey: SettingsKey.iCloudSyncEnabled) == nil, "device keys never come from iCloud")
        #expect(store.pullFromCloud(keys: [SettingsKey.appearance]).isEmpty)
    }

    @Test func pushSeedsOnlyMissingCloudValues() {
        let local = InMemoryKeyValueStore([SettingsKey.appearance: "light", SettingsKey.accentColorHex: "#123456"])
        let cloud = InMemoryKeyValueStore([SettingsKey.appearance: "dark"])
        SyncedSettingsStore(local: local, cloud: cloud).pushMissingToCloud()
        #expect(cloud.object(forKey: SettingsKey.appearance) as? String == "dark")
        #expect(cloud.object(forKey: SettingsKey.accentColorHex) as? String == "#123456")
    }

    @Test func withoutICloudItIsJustLocal() {
        let local = InMemoryKeyValueStore()
        let store = SyncedSettingsStore(local: local, cloud: nil)
        store.set("dark", forKey: SettingsKey.appearance)
        #expect(store.object(forKey: SettingsKey.appearance) as? String == "dark")
        #expect(store.pullFromCloud().isEmpty)
    }
}
