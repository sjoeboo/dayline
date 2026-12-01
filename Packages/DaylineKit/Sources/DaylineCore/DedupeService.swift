import DaylineModels
import DaylineParsing
import Foundation
import SwiftData

/// Merges duplicates that CloudKit can create when two devices make "the same" thing offline (PROJECT.md §4.1, D28):
/// folders and tags with the same normalized name, lists with the same normalized name in the same folder, and
/// dismissed calendar events with the same event and day.
///
/// Every device must pick the same survivor, or two devices deduping at once could each delete the other's copy. The
/// survivor is the oldest by `createdAt`, ties (and tags, which have no `createdAt`) broken by the smallest UUID
/// string. Relationships are re-pointed to the survivor before the duplicates are deleted. Idempotent.
@MainActor
public struct DedupeService {
    public struct Report: Equatable, Sendable {
        public var folders = 0
        public var lists = 0
        public var tags = 0
        public var dismissedEvents = 0

        public var total: Int { folders + lists + tags + dismissedEvents }
        public init() {}
    }

    public let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date) {
        self.context = context
        self.now = now
    }

    /// Runs every pass and saves if anything changed.
    @discardableResult
    public func run() throws -> Report {
        var report = Report()
        report.folders = try mergeFolders()
        report.lists = try mergeLists()
        report.tags = try mergeTags()
        report.dismissedEvents = try mergeDismissedEvents()
        if report.total > 0 { try context.save() }
        return report
    }

    // MARK: - Passes

    private func mergeFolders() throws -> Int {
        let groups = Dictionary(grouping: try context.fetch(FetchDescriptor<Folder>())) {
            NameNormalization.key($0.name)
        }
        var removed = 0
        let stamp = now()
        for duplicates in groups.values where duplicates.count > 1 {
            let ordered = duplicates.sorted(by: Self.older)
            let survivor = ordered[0]
            for duplicate in ordered.dropFirst() {
                for list in duplicate.lists ?? [] {
                    list.folder = survivor
                    list.updatedAt = stamp
                }
                if survivor.colorHex == nil { survivor.colorHex = duplicate.colorHex }
                survivor.isCollapsed = survivor.isCollapsed && duplicate.isCollapsed
                context.delete(duplicate)
                removed += 1
            }
            survivor.updatedAt = stamp
        }
        return removed
    }

    private func mergeLists() throws -> Int {
        let lists = try context.fetch(FetchDescriptor<TaskList>())
        let groups = Dictionary(grouping: lists) { list in
            "\(list.folder?.id.uuidString ?? "-")|\(NameNormalization.key(list.name))"
        }
        var removed = 0
        let stamp = now()
        for duplicates in groups.values where duplicates.count > 1 {
            let ordered = duplicates.sorted(by: Self.older)
            let survivor = ordered[0]
            for duplicate in ordered.dropFirst() {
                for task in duplicate.tasks ?? [] {
                    task.list = survivor
                    task.updatedAt = stamp
                }
                if survivor.colorHex == nil { survivor.colorHex = duplicate.colorHex }
                if survivor.symbolName == nil { survivor.symbolName = duplicate.symbolName }
                // Keep it visible if either copy was.
                survivor.isArchived = survivor.isArchived && duplicate.isArchived
                context.delete(duplicate)
                removed += 1
            }
            survivor.updatedAt = stamp
        }
        return removed
    }

    private func mergeTags() throws -> Int {
        let groups = Dictionary(grouping: try context.fetch(FetchDescriptor<Tag>())) {
            NameNormalization.key($0.name)
        }
        var removed = 0
        let stamp = now()
        for duplicates in groups.values where duplicates.count > 1 {
            let ordered = duplicates.sorted { $0.id.uuidString < $1.id.uuidString }
            let survivor = ordered[0]
            for duplicate in ordered.dropFirst() {
                for task in duplicate.tasks ?? [] {
                    var tags = (task.tags ?? []).filter { $0.persistentModelID != duplicate.persistentModelID }
                    if !tags.contains(where: { $0.persistentModelID == survivor.persistentModelID }) {
                        tags.append(survivor)
                    }
                    task.tags = tags
                    task.updatedAt = stamp
                }
                if survivor.colorHex == nil { survivor.colorHex = duplicate.colorHex }
                context.delete(duplicate)
                removed += 1
            }
        }
        return removed
    }

    private func mergeDismissedEvents() throws -> Int {
        let groups = Dictionary(grouping: try context.fetch(FetchDescriptor<DismissedEvent>())) {
            "\($0.eventExternalID)|\($0.occurrenceDay)"
        }
        var removed = 0
        for duplicates in groups.values where duplicates.count > 1 {
            let ordered = duplicates.sorted {
                ($0.dismissedAt, $0.id.uuidString) < ($1.dismissedAt, $1.id.uuidString)
            }
            for duplicate in ordered.dropFirst() {
                context.delete(duplicate)
                removed += 1
            }
        }
        return removed
    }

    // MARK: - Survivor order

    private static func older(_ lhs: Folder, _ rhs: Folder) -> Bool {
        (lhs.createdAt, lhs.id.uuidString) < (rhs.createdAt, rhs.id.uuidString)
    }

    private static func older(_ lhs: TaskList, _ rhs: TaskList) -> Bool {
        (lhs.createdAt, lhs.id.uuidString) < (rhs.createdAt, rhs.id.uuidString)
    }
}
