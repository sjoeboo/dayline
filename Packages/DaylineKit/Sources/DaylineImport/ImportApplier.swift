import DaylineModels
import DaylineParsing
import Foundation
import SwiftData

/// Writes an `ImportPlan` into the store in one save, and can take it back out (§5.11, D32).
///
/// - Records whose UUID already exists are skipped or overwritten (`Conflict`).
/// - A tag that matches an existing tag by normalized name (and not by UUID) reuses the existing tag, so imports
///   never create a second "@work".
/// - Imports from other apps go into a new "Imported from …" folder, placed after existing folders; the name gets a
///   number if that folder already exists.
@MainActor
public enum ImportApplier {
    public enum Conflict: String, Sendable, CaseIterable {
        case skip, overwrite
    }

    /// What `apply` created, which is exactly what `undo` deletes. Overwritten records can't be undone.
    public struct Result: Equatable, Sendable {
        public var folderIDs: [UUID] = []
        public var listIDs: [UUID] = []
        public var tagIDs: [UUID] = []
        public var taskIDs: [UUID] = []
        public var dismissedEventIDs: [UUID] = []
        public var completionIDs: [UUID] = []
        public var skipped = 0
        public var overwritten = 0

        public var createdCount: Int {
            folderIDs.count + listIDs.count + tagIDs.count + taskIDs.count + dismissedEventIDs.count
                + completionIDs.count
        }

        public init() {}
    }

    public static func apply(
        _ plan: ImportPlan, to context: ModelContext, conflict: Conflict = .skip, now: Date
    ) throws -> Result {
        var result = Result()
        let payload = plan.payload
        let overwrite = conflict == .overwrite

        var folders = Dictionary(try context.fetch(FetchDescriptor<Folder>()).map { ($0.id, $0) }) { a, _ in a }
        var lists = Dictionary(try context.fetch(FetchDescriptor<TaskList>()).map { ($0.id, $0) }) { a, _ in a }
        var tags = Dictionary(try context.fetch(FetchDescriptor<Tag>()).map { ($0.id, $0) }) { a, _ in a }
        let tasks = Dictionary(try context.fetch(FetchDescriptor<TodoTask>()).map { ($0.id, $0) }) { a, _ in a }
        let dismissed = try context.fetch(FetchDescriptor<DismissedEvent>())
        let isForeign = plan.source != .dayline
        let folderBase = isForeign ? (folders.values.map(\.sortOrder).max() ?? -1) + 1 : 0
        let tagBase = isForeign ? (tags.values.map(\.sortOrder).max() ?? -1) + 1 : 0

        // Folders.
        for record in payload.folders {
            if let existing = folders[record.id] {
                if overwrite {
                    update(existing, from: record)
                    result.overwritten += 1
                } else {
                    result.skipped += 1
                }
                continue
            }
            var record = record
            if isForeign {
                record.name = uniqueName(record.name, among: folders.values.map(\.name))
                record.sortOrder += folderBase
            }
            let folder = Folder(name: record.name, now: record.createdAt)
            folder.id = record.id
            update(folder, from: record)
            context.insert(folder)
            folders[record.id] = folder
            result.folderIDs.append(record.id)
        }

        // Tags: by UUID, then by name.
        var tagMap: [UUID: Tag] = [:]
        var tagsByName = Dictionary(tags.values.map { (NameNormalization.key($0.name), $0) }) { a, _ in a }
        for record in payload.tags {
            if let existing = tags[record.id] {
                if overwrite {
                    existing.name = record.name
                    existing.colorHex = record.colorHex
                    existing.sortOrder = record.sortOrder
                    result.overwritten += 1
                } else {
                    result.skipped += 1
                }
                tagMap[record.id] = existing
            } else if let existing = tagsByName[NameNormalization.key(record.name)] {
                tagMap[record.id] = existing
            } else {
                let tag = Tag(name: record.name, colorHex: record.colorHex, sortOrder: record.sortOrder + tagBase)
                tag.id = record.id
                context.insert(tag)
                tags[record.id] = tag
                tagMap[record.id] = tag
                tagsByName[NameNormalization.key(record.name)] = tag
                result.tagIDs.append(record.id)
            }
        }

        // Lists.
        for record in payload.lists {
            if let existing = lists[record.id] {
                if overwrite {
                    update(existing, from: record, folders: folders)
                    result.overwritten += 1
                } else {
                    result.skipped += 1
                }
                continue
            }
            let list = TaskList(name: record.name, now: record.createdAt)
            list.id = record.id
            update(list, from: record, folders: folders)
            context.insert(list)
            lists[record.id] = list
            result.listIDs.append(record.id)
        }

        // Tasks.
        var seenTaskIDs = Set<UUID>()
        // A file that lists the same task twice imports it once (m11).
        for record in payload.tasks where seenTaskIDs.insert(record.id).inserted {
            let task: TodoTask
            if let existing = tasks[record.id] {
                guard overwrite else {
                    result.skipped += 1
                    continue
                }
                task = existing
                for subtask in existing.subtasks ?? [] { context.delete(subtask) }
                existing.subtasks = []
                result.overwritten += 1
            } else {
                task = TodoTask(title: record.title, now: record.createdAt)
                task.id = record.id
                context.insert(task)
                result.taskIDs.append(record.id)
            }
            update(task, from: record, lists: lists, tags: tagMap, context: context)
        }

        // Dismissed events: also skip ones that already exist under another UUID.
        var dismissedKeys = Set(dismissed.map { "\($0.eventExternalID)|\($0.occurrenceDay)" })
        let dismissedIDs = Set(dismissed.map(\.id))
        for record in payload.dismissedEvents {
            let key = "\(record.eventExternalID)|\(record.occurrenceDay)"
            guard !dismissedIDs.contains(record.id), !dismissedKeys.contains(key) else {
                result.skipped += 1
                continue
            }
            let event = DismissedEvent(
                eventExternalID: record.eventExternalID, occurrenceDay: record.occurrenceDay,
                dismissedAt: record.dismissedAt)
            event.id = record.id
            context.insert(event)
            dismissedKeys.insert(key)
            result.dismissedEventIDs.append(record.id)
        }

        // Completion history: by UUID, never overwritten.
        let existingCompletions = Set(try context.fetch(FetchDescriptor<Completion>()).map(\.id))
        for record in payload.completions where !existingCompletions.contains(record.id) {
            let completion = Completion(
                taskID: record.taskID, title: record.title, listID: record.listID, completedAt: record.completedAt,
                wasRepeating: record.wasRepeating)
            completion.id = record.id
            context.insert(completion)
            result.completionIDs.append(record.id)
        }

        try context.save()
        return result
    }

    /// Deletes everything `apply` created (tasks first, so lists and folders go empty), and saves.
    public static func undo(_ result: Result, in context: ModelContext) throws {
        try delete(TodoTask.self, ids: result.taskIDs, in: context)
        try delete(TaskList.self, ids: result.listIDs, in: context)
        try delete(Folder.self, ids: result.folderIDs, in: context)
        try delete(Tag.self, ids: result.tagIDs, in: context)
        try delete(DismissedEvent.self, ids: result.dismissedEventIDs, in: context)
        try delete(Completion.self, ids: result.completionIDs, in: context)
        try context.save()
    }

    // MARK: - Helpers

    private static func delete<Model: PersistentModel & Identifiable>(
        _ type: Model.Type, ids: [UUID], in context: ModelContext
    ) throws where Model.ID == UUID {
        guard !ids.isEmpty else { return }
        let wanted = Set(ids)
        for model in try context.fetch(FetchDescriptor<Model>()) where wanted.contains(model.id) {
            context.delete(model)
        }
    }

    private static func update(_ folder: Folder, from record: FolderRecord) {
        folder.name = record.name
        folder.colorHex = record.colorHex
        folder.sortOrder = record.sortOrder
        folder.isCollapsed = record.isCollapsed
        folder.createdAt = record.createdAt
        folder.updatedAt = record.updatedAt
    }

    private static func update(_ list: TaskList, from record: ListRecord, folders: [UUID: Folder]) {
        list.name = record.name
        list.colorHex = record.colorHex
        list.symbolName = record.symbolName
        list.folder = record.folderID.flatMap { folders[$0] }
        list.sortOrder = record.sortOrder
        list.isArchived = record.isArchived
        list.listKind = record.kind.flatMap(ListKind.init(rawValue:)) ?? .tasks
        list.createdAt = record.createdAt
        list.updatedAt = record.updatedAt
    }

    private static func update(
        _ task: TodoTask, from record: TaskRecord, lists: [UUID: TaskList], tags: [UUID: Tag], context: ModelContext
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
        var seen = Set<PersistentIdentifier>()
        task.tags = record.tagIDs.compactMap { tags[$0] }.filter { seen.insert($0.persistentModelID).inserted }
        task.subtasks = record.subtasks.map { subtaskRecord in
            let subtask = Subtask(title: subtaskRecord.title, sortOrder: subtaskRecord.sortOrder)
            subtask.id = subtaskRecord.id
            subtask.isCompleted = subtaskRecord.isCompleted
            context.insert(subtask)
            return subtask
        }
        task.sortOrder = record.sortOrder
        task.createdAt = record.createdAt
        task.updatedAt = record.updatedAt
    }

    /// `name`, or "name 2", "name 3", … if that's taken (compared normalized).
    static func uniqueName(_ name: String, among existing: [String]) -> String {
        let taken = Set(existing.map(NameNormalization.key))
        guard taken.contains(NameNormalization.key(name)) else { return name }
        var number = 2
        while taken.contains(NameNormalization.key("\(name) \(number)")) { number += 1 }
        return "\(name) \(number)"
    }
}
