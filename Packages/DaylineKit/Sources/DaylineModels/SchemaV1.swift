import Foundation
import SwiftData

/// Version 1 of the persistent schema (PROJECT.md §4.2).
///
/// CloudKit rules (§4.1), enforced by `CloudKitCompatibilityTests`:
/// - no `@Attribute(.unique)`;
/// - every attribute is optional or has a default value;
/// - every relationship is optional, has an inverse, and never uses `.deny`.
///
/// After the first CloudKit deploy, only additive changes are allowed, made in a new `SchemaV2`.
/// Defaults never read the clock: timestamps default to `.distantPast` and are set from an injected `now` in `init`.
public enum SchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [Folder.self, TaskList.self, Tag.self, TodoTask.self, Subtask.self, DismissedEvent.self]
    }

    @Model
    public final class Folder {
        public var id: UUID = UUID()
        public var name: String = ""
        public var colorHex: String?
        public var sortOrder: Double = 0
        public var isCollapsed: Bool = false
        public var createdAt: Date = Date.distantPast
        public var updatedAt: Date = Date.distantPast

        /// Deleting a folder keeps its lists; they move to "no folder".
        @Relationship(deleteRule: .nullify, inverse: \TaskList.folder)
        public var lists: [TaskList]? = []

        public init(name: String, colorHex: String? = nil, sortOrder: Double = 0, now: Date) {
            self.name = name
            self.colorHex = colorHex
            self.sortOrder = sortOrder
            self.createdAt = now
            self.updatedAt = now
        }
    }

    @Model
    public final class TaskList {
        public var id: UUID = UUID()
        public var name: String = ""
        public var colorHex: String?
        public var symbolName: String?
        public var sortOrder: Double = 0
        public var isArchived: Bool = false
        public var createdAt: Date = Date.distantPast
        public var updatedAt: Date = Date.distantPast

        public var folder: Folder?

        /// Deleting a list deletes its tasks.
        @Relationship(deleteRule: .cascade, inverse: \TodoTask.list)
        public var tasks: [TodoTask]? = []

        public init(
            name: String, colorHex: String? = nil, symbolName: String? = nil, folder: Folder? = nil,
            sortOrder: Double = 0, now: Date
        ) {
            self.name = name
            self.colorHex = colorHex
            self.symbolName = symbolName
            self.folder = folder
            self.sortOrder = sortOrder
            self.createdAt = now
            self.updatedAt = now
        }
    }

    @Model
    public final class Tag {
        public var id: UUID = UUID()
        /// Stored without the leading `@`. Emoji allowed.
        public var name: String = ""
        public var colorHex: String?
        public var sortOrder: Double = 0

        @Relationship(deleteRule: .nullify, inverse: \TodoTask.tags)
        public var tasks: [TodoTask]? = []

        public init(name: String, colorHex: String? = nil, sortOrder: Double = 0) {
            self.name = name
            self.colorHex = colorHex
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class TodoTask {
        public var id: UUID = UUID()
        public var title: String = ""
        public var notesMarkdown: String = ""
        /// 0 none, 1 low, 2 medium, 3 high. Use `priorityLevel` for the typed view.
        public var priority: Int = 0

        /// Floating due day, `yyyy-MM-dd`; nil = no date. Use `dueLocalDay`.
        public var dueDay: String?
        /// Minutes after midnight; nil = all-day. Use `dueTime`.
        public var dueMinute: Int?
        /// Only meaningful together with `dueMinute`.
        public var durationMinutes: Int?

        /// JSON-encoded `[Int]` of minutes-before-due. Use `reminderOffsets`.
        ///
        /// Stored as `Data` on purpose. A plain `[Int]` property would go through SwiftData's implicit transformable
        /// encoding, whose on-disk format is private, and CloudKit mirrors it as an opaque blob anyway. Owning the
        /// encoding keeps the format stable and documented across schema versions and the JSON export.
        public var reminderOffsetsData: Data?

        /// JSON-encoded `RecurrenceRule`; nil = doesn't repeat. Use `recurrenceRule`.
        public var recurrence: Data?

        public var isCompleted: Bool = false
        public var completedAt: Date?

        /// nil = Inbox (the Inbox is virtual, PROJECT.md D7).
        public var list: TaskList?
        public var tags: [Tag]? = []

        @Relationship(deleteRule: .cascade, inverse: \Subtask.task)
        public var subtasks: [Subtask]? = []

        public var sortOrder: Double = 0
        public var createdAt: Date = Date.distantPast
        public var updatedAt: Date = Date.distantPast

        public init(title: String, list: TaskList? = nil, sortOrder: Double = 0, now: Date) {
            self.title = title
            self.list = list
            self.sortOrder = sortOrder
            self.createdAt = now
            self.updatedAt = now
        }
    }

    @Model
    public final class Subtask {
        public var id: UUID = UUID()
        public var title: String = ""
        public var isCompleted: Bool = false
        public var sortOrder: Double = 0

        public var task: TodoTask?

        public init(title: String, sortOrder: Double = 0) {
            self.title = title
            self.sortOrder = sortOrder
        }
    }

    /// A calendar event the user dismissed inside Dayline (PROJECT.md D12). Never written back to the calendar.
    @Model
    public final class DismissedEvent {
        public var id: UUID = UUID()
        /// `EKEvent.calendarItemExternalIdentifier`, stable across devices.
        public var eventExternalID: String = ""
        /// `yyyy-MM-dd`; distinguishes instances of a recurring event.
        public var occurrenceDay: String = ""
        public var dismissedAt: Date = Date.distantPast

        public init(eventExternalID: String, occurrenceDay: String, dismissedAt: Date) {
            self.eventExternalID = eventExternalID
            self.occurrenceDay = occurrenceDay
            self.dismissedAt = dismissedAt
        }
    }
}

/// Version 2 (D36): adds `Completion`, a record of each time a task was completed, for history and stats. Additive
/// only (a new entity, no changes to V1's), as CloudKit requires; the V1 model types carry over unchanged.
public enum SchemaV2: VersionedSchema {
    public static let versionIdentifier = Schema.Version(2, 0, 0)

    public static var models: [any PersistentModel.Type] { SchemaV1.models + [Completion.self] }

    /// One completion. Not a relationship: history outlives the task, and the title/list are copied for that reason.
    @Model
    public final class Completion {
        public var id: UUID = UUID()
        /// The task's `id` (a value, not a relationship).
        public var taskID: UUID?
        public var title: String = ""
        public var listID: UUID?
        public var completedAt: Date = Date.distantPast
        public var wasRepeating: Bool = false

        public init(taskID: UUID?, title: String, listID: UUID?, completedAt: Date, wasRepeating: Bool) {
            self.taskID = taskID
            self.title = title
            self.listID = listID
            self.completedAt = completedAt
            self.wasRepeating = wasRepeating
        }
    }
}

// The current schema's types. A new version adds its new types here and keeps these pointing at the latest.
public typealias Folder = SchemaV1.Folder
public typealias TaskList = SchemaV1.TaskList
public typealias Tag = SchemaV1.Tag
public typealias TodoTask = SchemaV1.TodoTask
public typealias Subtask = SchemaV1.Subtask
public typealias DismissedEvent = SchemaV1.DismissedEvent
public typealias Completion = SchemaV2.Completion

/// The schema the app runs on.
public typealias CurrentSchema = SchemaV2

/// Migration plan: every version, oldest first, with a stage between each pair. V1 → V2 only adds an entity, so it's
/// lightweight.
public enum DaylineMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    public static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}
