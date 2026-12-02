import DaylineModels
import Foundation
import SwiftData

/// Builds the full Dayline JSON export from the store (§5.11). Output order is stable (by sort order, then id), and
/// dates are rounded to the millisecond, so exporting the same data twice gives the same bytes.
@MainActor
public enum DaylineExporter {
    public static func document(
        from context: ModelContext, settings: [String: SettingValue] = [:], exportedAt: Date, generator: String? = nil
    ) throws -> DaylineExport {
        let r = ExportDate.rounded
        let folders = try context.fetch(FetchDescriptor<Folder>()).map {
            FolderRecord(
                id: $0.id, name: $0.name, colorHex: $0.colorHex, sortOrder: $0.sortOrder, isCollapsed: $0.isCollapsed,
                createdAt: r($0.createdAt), updatedAt: r($0.updatedAt))
        }
        let lists = try context.fetch(FetchDescriptor<TaskList>()).map {
            ListRecord(
                id: $0.id, name: $0.name, colorHex: $0.colorHex, symbolName: $0.symbolName, folderID: $0.folder?.id,
                sortOrder: $0.sortOrder, isArchived: $0.isArchived,
                kind: $0.listKind == .tasks ? nil : $0.kind, createdAt: r($0.createdAt),
                updatedAt: r($0.updatedAt))
        }
        let tags = try context.fetch(FetchDescriptor<Tag>()).map {
            TagRecord(id: $0.id, name: $0.name, colorHex: $0.colorHex, sortOrder: $0.sortOrder)
        }
        let tasks = try context.fetch(FetchDescriptor<TodoTask>()).map { task in
            TaskRecord(
                id: task.id, title: task.title, notes: task.notesMarkdown, priority: task.priority,
                dueDay: task.dueDay, dueMinute: task.dueMinute, durationMinutes: task.durationMinutes,
                reminderOffsets: task.reminderOffsets, recurrence: task.recurrenceRule,
                isCompleted: task.isCompleted, completedAt: task.completedAt.map(r), listID: task.list?.id,
                tagIDs: (task.tags ?? []).map(\.id).sorted { $0.uuidString < $1.uuidString },
                subtasks: task.orderedSubtasks.map {
                    SubtaskRecord(id: $0.id, title: $0.title, isCompleted: $0.isCompleted, sortOrder: $0.sortOrder)
                },
                sortOrder: task.sortOrder, createdAt: r(task.createdAt), updatedAt: r(task.updatedAt))
        }
        let dismissed = try context.fetch(FetchDescriptor<DismissedEvent>()).map {
            DismissedEventRecord(
                id: $0.id, eventExternalID: $0.eventExternalID, occurrenceDay: $0.occurrenceDay,
                dismissedAt: r($0.dismissedAt))
        }
        let completions = try context.fetch(FetchDescriptor<Completion>()).map {
            CompletionRecord(
                id: $0.id, taskID: $0.taskID, title: $0.title, listID: $0.listID, completedAt: r($0.completedAt),
                wasRepeating: $0.wasRepeating)
        }
        .sorted { ($0.completedAt, $0.id.uuidString) < ($1.completedAt, $1.id.uuidString) }
        return DaylineExport(
            exportedAt: r(exportedAt), generator: generator,
            folders: folders.sorted(by: ordered), lists: lists.sorted(by: ordered), tags: tags.sorted(by: ordered),
            tasks: tasks.sorted(by: ordered), dismissedEvents: dismissed.sorted { $0.id.uuidString < $1.id.uuidString },
            completions: completions, settings: settings)
    }

    /// `Dayline-Export-YYYY-MM-DD.json`, dated in `calendar`'s time zone.
    nonisolated public static func fileName(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "Dayline-Export-%04d-%02d-%02d.json", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func ordered(_ lhs: FolderRecord, _ rhs: FolderRecord) -> Bool {
        (lhs.sortOrder, lhs.id.uuidString) < (rhs.sortOrder, rhs.id.uuidString)
    }

    private static func ordered(_ lhs: ListRecord, _ rhs: ListRecord) -> Bool {
        (lhs.sortOrder, lhs.id.uuidString) < (rhs.sortOrder, rhs.id.uuidString)
    }

    private static func ordered(_ lhs: TagRecord, _ rhs: TagRecord) -> Bool {
        (lhs.sortOrder, lhs.id.uuidString) < (rhs.sortOrder, rhs.id.uuidString)
    }

    private static func ordered(_ lhs: TaskRecord, _ rhs: TaskRecord) -> Bool {
        (lhs.sortOrder, lhs.id.uuidString) < (rhs.sortOrder, rhs.id.uuidString)
    }
}
