import Foundation

/// Every synced entity as flat JSON fields: the shape the sync engine compares and merges (D46). Converts to and from
/// a `DaylineExport`, field by field through each record's `Codable`, so a field added to a record (additively, D32)
/// syncs with no change here.
///
/// Null fields are left out, so "absent" and "cleared" compare equal.
public struct WireSnapshot: Hashable, Sendable {
    public var entities: [EntityKey: [String: JSONValue]]

    public init(entities: [EntityKey: [String: JSONValue]] = [:]) {
        self.entities = entities.mapValues { $0.filter { $0.value != .null } }.filter { !$0.value.isEmpty }
    }

    public init(_ export: DaylineExport) throws {
        var entities: [EntityKey: [String: JSONValue]] = [:]
        func add(_ kind: EntityKind, _ id: UUID, _ record: some Encodable) throws {
            guard var fields = try JSONValue(encoding: record).objectValue else { return }
            fields["id"] = nil
            entities[EntityKey(kind, id)] = fields
        }
        for folder in export.folders { try add(.folder, folder.id, folder) }
        for list in export.lists { try add(.list, list.id, list) }
        for tag in export.tags { try add(.tag, tag.id, tag) }
        for task in export.tasks {
            var record = task
            record.subtasks = []
            try add(.task, task.id, record)
            entities[EntityKey(.task, task.id)]?["subtasks"] = nil
            for subtask in task.subtasks {
                try add(.subtask, subtask.id, subtask)
                entities[EntityKey(.subtask, subtask.id)]?["taskID"] = .string(task.id.uuidString)
            }
        }
        for event in export.dismissedEvents { try add(.dismissedEvent, event.id, event) }
        for completion in export.completions { try add(.completion, completion.id, completion) }
        for (key, value) in export.settings {
            entities[EntityKey(.setting, key)] = ["value": try JSONValue(encoding: value)]
        }
        self.init(entities: entities)
    }

    /// The export these entities describe, in the exporter's stable order. References to entities that aren't here
    /// (a list deleted on one device while another added a task to it) are repaired the way the store's delete rules
    /// would: the task goes to the Inbox, the list leaves its folder, the tag drops off, the orphaned subtask goes.
    /// Entities that don't decode (a newer device's shape this one can't read) are skipped.
    public func export(exportedAt: Date, generator: String? = nil) -> DaylineExport {
        func records<T: Decodable>(_ kind: EntityKind, as type: T.Type, extra: [String: JSONValue] = [:]) -> [T] {
            entities.filter { $0.key.kind == kind }.compactMap { key, fields in
                var object = fields.merging(extra) { current, _ in current }
                object["id"] = .string(key.id)
                return try? JSONValue.object(object).decode(as: T.self)
            }
        }
        var folders: [FolderRecord] = records(.folder, as: FolderRecord.self)
        let folderIDs = Set(folders.map(\.id))
        var lists: [ListRecord] = records(.list, as: ListRecord.self)
        for index in lists.indices where lists[index].folderID.map({ !folderIDs.contains($0) }) ?? false {
            lists[index].folderID = nil
        }
        let listIDs = Set(lists.map(\.id))
        let tags: [TagRecord] = records(.tag, as: TagRecord.self)
        let tagIDs = Set(tags.map(\.id))

        var subtasksByTask: [UUID: [SubtaskRecord]] = [:]
        for (key, fields) in entities where key.kind == .subtask {
            guard let taskID = fields["taskID"]?.stringValue.flatMap(UUID.init(uuidString:)) else { continue }
            var object = fields
            object["id"] = .string(key.id)
            object["taskID"] = nil
            if let subtask = try? JSONValue.object(object).decode(as: SubtaskRecord.self) {
                subtasksByTask[taskID, default: []].append(subtask)
            }
        }
        var tasks: [TaskRecord] = records(.task, as: TaskRecord.self)
        for index in tasks.indices {
            if let listID = tasks[index].listID, !listIDs.contains(listID) { tasks[index].listID = nil }
            tasks[index].tagIDs = tasks[index].tagIDs.filter(tagIDs.contains)
            tasks[index].subtasks = (subtasksByTask[tasks[index].id] ?? []).sorted {
                ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString)
            }
        }
        var settings: [String: SettingValue] = [:]
        for (key, fields) in entities where key.kind == .setting {
            if let value = try? fields["value"]?.decode(as: SettingValue.self) { settings[key.id] = value }
        }
        folders.sort { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
        lists.sort { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
        return DaylineExport(
            exportedAt: exportedAt, generator: generator, folders: folders, lists: lists,
            tags: tags.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) },
            tasks: tasks.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) },
            dismissedEvents: records(.dismissedEvent, as: DismissedEventRecord.self).sorted {
                $0.id.uuidString < $1.id.uuidString
            },
            completions: records(.completion, as: CompletionRecord.self).sorted {
                ($0.completedAt, $0.id.uuidString) < ($1.completedAt, $1.id.uuidString)
            },
            settings: settings)
    }
}

/// Turns local edits into operations (D46): compares what last synced with the store as it is now, field by field.
///
/// Comparing snapshots, rather than recording each write as it happens, catches every writer: the app, the widget and
/// share extension (other processes), imports, dedupe and rollover.
public enum ChangeDetector {
    /// The operations that turn `old` into `new`, in a stable order. Each set is stamped from the entity's `updatedAt`
    /// when it has one (the edit time), otherwise `now`; deletes are stamped `now`.
    public static func operations(
        from old: WireSnapshot, to new: WireSnapshot, clock: inout HybridClock, now: Date
    ) -> [SyncOperation] {
        var operations: [SyncOperation] = []
        for key in new.entities.keys.sorted() {
            let fields = new.entities[key]!
            let previous = old.entities[key] ?? [:]
            let changed = Set(fields.keys).union(previous.keys).filter { fields[$0] != previous[$0] }.sorted()
            guard !changed.isEmpty else { continue }
            let edited = fields["updatedAt"]?.stringValue.flatMap(ExportDate.date) ?? now
            for field in changed {
                operations.append(.set(key, field, fields[field] ?? .null, at: clock.next(physical: edited)))
            }
        }
        for key in old.entities.keys.sorted() where new.entities[key] == nil {
            operations.append(.delete(key, at: clock.next(physical: now)))
        }
        return operations
    }
}
