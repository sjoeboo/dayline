import DaylineImport
import DaylineModels
import DaylineWire
import Foundation
import SwiftData

/// Writes another device's changes into the store (D47): given the store as it is (`current`) and as it should be
/// (`target`), updates the models whose fields differ (by UUID, in place, so relationships and SwiftUI identity
/// survive), inserts new ones and deletes ones that are gone, in one save.
@MainActor
public enum SnapshotApplier {
    /// What changed, so the caller knows whether to reload, reschedule and so on.
    public struct Changes: Equatable, Sendable {
        public var entities: Set<EntityKey> = []
        /// Synced settings that changed (only their new values).
        public var settings: [String: SettingValue] = [:]
        public var isEmpty: Bool { entities.isEmpty && settings.isEmpty }
    }

    /// `target` with `delta` laid over it: the fields in `delta.updates` replace (`.null` removes), the keys in
    /// `delta.deletes` go.
    public static func overlay(_ delta: Delta, on base: WireSnapshot) -> WireSnapshot {
        var entities = base.entities
        for (key, fields) in delta.updates {
            var merged = entities[key] ?? [:]
            for (field, value) in fields { merged[field] = value == .null ? nil : value }
            entities[key] = merged
        }
        for key in delta.deletes { entities[key] = nil }
        return WireSnapshot(entities: entities)
    }

    /// The field changes that turn `from` into `to`.
    public struct Delta: Equatable, Sendable {
        public var updates: [EntityKey: [String: JSONValue]] = [:]
        public var deletes: Set<EntityKey> = []
        public var isEmpty: Bool { updates.isEmpty && deletes.isEmpty }

        public init(from old: WireSnapshot, to new: WireSnapshot) {
            for key in Set(old.entities.keys).union(new.entities.keys) where old.entities[key] != new.entities[key] {
                guard let fields = new.entities[key] else {
                    deletes.insert(key)
                    continue
                }
                let previous = old.entities[key] ?? [:]
                var changed: [String: JSONValue] = [:]
                for field in Set(fields.keys).union(previous.keys) where fields[field] != previous[field] {
                    changed[field] = fields[field] ?? .null
                }
                updates[key] = changed
            }
        }
    }

    /// Makes the store match `target`, touching only what differs from `current` (the store's own snapshot, taken
    /// just before). Settings aren't in the store: they come back in `Changes.settings` for the caller to apply.
    @discardableResult
    public static func apply(from current: WireSnapshot, to target: WireSnapshot, in context: ModelContext) throws
        -> Changes
    {
        var changes = Changes()
        for key in Set(current.entities.keys).union(target.entities.keys)
        where current.entities[key] != target.entities[key] {
            changes.entities.insert(key)
        }
        guard !changes.entities.isEmpty else { return changes }
        let export = target.export(exportedAt: .now)
        let touched = Set(changes.entities.map(\.kind))
        let ids = { (kind: EntityKind) in
            Set(changes.entities.filter { $0.kind == kind }.compactMap { UUID(uuidString: $0.id) })
        }

        var folders = try byID(Folder.self, in: context)
        var lists = try byID(TaskList.self, in: context)
        var tags = try byID(Tag.self, in: context)

        if touched.contains(.folder) {
            let wanted = ids(.folder)
            for record in export.folders where wanted.contains(record.id) {
                let folder =
                    folders[record.id] ?? insert(Folder(name: record.name, now: record.createdAt), record.id, context)
                folder.name = record.name
                folder.colorHex = record.colorHex
                folder.sortOrder = record.sortOrder
                folder.isCollapsed = record.isCollapsed
                folder.createdAt = record.createdAt
                folder.updatedAt = record.updatedAt
                folders[record.id] = folder
            }
        }
        if touched.contains(.tag) {
            let wanted = ids(.tag)
            for record in export.tags where wanted.contains(record.id) {
                let tag = tags[record.id] ?? insert(Tag(name: record.name), record.id, context)
                tag.name = record.name
                tag.colorHex = record.colorHex
                tag.sortOrder = record.sortOrder
                tags[record.id] = tag
            }
        }
        // Lists and tasks also change when a folder, list or tag they point at goes, so reconcile their references
        // whenever those kinds changed.
        if touched.contains(.list) || touched.contains(.folder) {
            let wanted = ids(.list)
            for record in export.lists {
                let existing = lists[record.id]
                guard wanted.contains(record.id) || existing?.folder?.id != record.folderID else { continue }
                let list = existing ?? insert(TaskList(name: record.name, now: record.createdAt), record.id, context)
                list.name = record.name
                list.colorHex = record.colorHex
                list.symbolName = record.symbolName
                list.folder = record.folderID.flatMap { folders[$0] }
                list.sortOrder = record.sortOrder
                list.isArchived = record.isArchived
                list.listKind = record.kind.flatMap(ListKind.init(rawValue:)) ?? .tasks
                list.createdAt = record.createdAt
                list.updatedAt = record.updatedAt
                lists[record.id] = list
            }
        }
        if !touched.isDisjoint(with: [.task, .subtask, .list, .tag]) {
            let wantedTasks = ids(.task)
            let subtaskParents = Set(
                changes.entities.filter { $0.kind == .subtask }.compactMap { key in
                    (target.entities[key] ?? current.entities[key])?["taskID"]?.stringValue.flatMap(UUID.init)
                })
            var tasks = try byID(TodoTask.self, in: context)
            for record in export.tasks {
                let existing = tasks[record.id]
                let referencesChanged =
                    existing.map {
                        $0.list?.id != record.listID
                            || Set(($0.tags ?? []).map(\.id)) != Set(record.tagIDs)
                    } ?? true
                guard wantedTasks.contains(record.id) || subtaskParents.contains(record.id) || referencesChanged
                else { continue }
                let task = existing ?? insert(TodoTask(title: record.title, now: record.createdAt), record.id, context)
                write(record, to: task, lists: lists, tags: tags, context: context)
                tasks[record.id] = task
            }
        }
        if touched.contains(.dismissedEvent) {
            let wanted = ids(.dismissedEvent)
            let existing = try byID(DismissedEvent.self, in: context)
            for record in export.dismissedEvents where wanted.contains(record.id) {
                let event =
                    existing[record.id]
                    ?? insert(
                        DismissedEvent(
                            eventExternalID: record.eventExternalID, occurrenceDay: record.occurrenceDay,
                            dismissedAt: record.dismissedAt), record.id, context)
                event.eventExternalID = record.eventExternalID
                event.occurrenceDay = record.occurrenceDay
                event.dismissedAt = record.dismissedAt
            }
        }
        if touched.contains(.completion) {
            let wanted = ids(.completion)
            let existing = try byID(Completion.self, in: context)
            for record in export.completions where wanted.contains(record.id) {
                let completion =
                    existing[record.id]
                    ?? insert(
                        Completion(
                            taskID: record.taskID, title: record.title, listID: record.listID,
                            completedAt: record.completedAt, wasRepeating: record.wasRepeating), record.id, context)
                completion.taskID = record.taskID
                completion.title = record.title
                completion.listID = record.listID
                completion.completedAt = record.completedAt
                completion.wasRepeating = record.wasRepeating
            }
        }

        // Deletes last, children first (a list's delete rule cascades to its tasks).
        let gone = changes.entities.filter { target.entities[$0] == nil }
        try delete(Subtask.self, ids: gone, kind: .subtask, in: context)
        try delete(TodoTask.self, ids: gone, kind: .task, in: context)
        try delete(TaskList.self, ids: gone, kind: .list, in: context)
        try delete(Folder.self, ids: gone, kind: .folder, in: context)
        try delete(Tag.self, ids: gone, kind: .tag, in: context)
        try delete(DismissedEvent.self, ids: gone, kind: .dismissedEvent, in: context)
        try delete(Completion.self, ids: gone, kind: .completion, in: context)

        for key in changes.entities where key.kind == .setting {
            if let value = export.settings[key.id] { changes.settings[key.id] = value }
        }
        changes.entities = changes.entities.filter { $0.kind != .setting }
        if context.hasChanges { try context.save() }
        return changes
    }

    // MARK: - Helpers

    private static func write(
        _ record: TaskRecord, to task: TodoTask, lists: [UUID: TaskList], tags: [UUID: Tag], context: ModelContext
    ) {
        task.title = record.title
        task.notesMarkdown = record.notes
        task.priority = min(max(record.priority, 0), 3)
        task.dueDay = record.dueDay
        task.dueMinute = record.dueMinute
        task.durationMinutes = record.durationMinutes
        task.reminderOffsets = record.reminderOffsets
        task.recurrenceRule = record.recurrence
        task.isCompleted = record.isCompleted
        task.completedAt = record.completedAt
        task.list = record.listID.flatMap { lists[$0] }
        var seen = Set<UUID>()
        task.tags = record.tagIDs.compactMap { tags[$0] }.filter { seen.insert($0.id).inserted }
        // Subtasks in place, by UUID.
        var existing = Dictionary((task.subtasks ?? []).map { ($0.id, $0) }) { first, _ in first }
        var subtasks: [Subtask] = []
        for subtaskRecord in record.subtasks {
            let subtask =
                existing.removeValue(forKey: subtaskRecord.id)
                ?? insert(
                    Subtask(title: subtaskRecord.title, sortOrder: subtaskRecord.sortOrder), subtaskRecord.id, context)
            subtask.title = subtaskRecord.title
            subtask.isCompleted = subtaskRecord.isCompleted
            subtask.sortOrder = subtaskRecord.sortOrder
            subtasks.append(subtask)
        }
        for leftover in existing.values { context.delete(leftover) }
        task.subtasks = subtasks
        task.sortOrder = record.sortOrder
        task.createdAt = record.createdAt
        task.updatedAt = record.updatedAt
    }

    private static func insert<Model: PersistentModel>(_ model: Model, _ id: UUID, _ context: ModelContext) -> Model
    where Model: IdentifiedModel {
        model.id = id
        context.insert(model)
        return model
    }

    private static func byID<Model: PersistentModel & IdentifiedModel>(_ type: Model.Type, in context: ModelContext)
        throws -> [UUID: Model]
    {
        Dictionary(try context.fetch(FetchDescriptor<Model>()).map { ($0.id, $0) }) { first, _ in first }
    }

    private static func delete<Model: PersistentModel & IdentifiedModel>(
        _ type: Model.Type, ids keys: Set<EntityKey>, kind: EntityKind, in context: ModelContext
    ) throws {
        let wanted = Set(keys.filter { $0.kind == kind }.compactMap { UUID(uuidString: $0.id) })
        guard !wanted.isEmpty else { return }
        for model in try context.fetch(FetchDescriptor<Model>()) where wanted.contains(model.id) {
            context.delete(model)
        }
    }
}

/// The models the applier writes by UUID.
public protocol IdentifiedModel: AnyObject {
    var id: UUID { get set }
}

extension Folder: IdentifiedModel {}
extension TaskList: IdentifiedModel {}
extension Tag: IdentifiedModel {}
extension TodoTask: IdentifiedModel {}
extension Subtask: IdentifiedModel {}
extension DismissedEvent: IdentifiedModel {}
extension Completion: IdentifiedModel {}
