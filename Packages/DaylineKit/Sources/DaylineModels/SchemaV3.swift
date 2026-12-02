import Foundation
import SwiftData

/// Version 3 (D42): lists get a `kind`, so a list can be a checklist (groceries, gift ideas) rather than dated tasks.
/// One new attribute with a default, so the migration is lightweight and the change is additive for CloudKit.
///
/// SwiftData versions whole model graphs, so every model that points at `TaskList` (directly or through `TodoTask`)
/// gets a V3 copy; `DismissedEvent` and `Completion` have no relationships and carry over from earlier versions.
public enum SchemaV3: VersionedSchema {
    public static let versionIdentifier = Schema.Version(3, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [
            Folder.self, TaskList.self, Tag.self, TodoTask.self, Subtask.self, SchemaV1.DismissedEvent.self,
            SchemaV2.Completion.self,
        ]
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
        /// `ListKind` raw value (D42): "tasks" or "checklist". Use `listKind`.
        public var kind: String = ListKind.tasks.rawValue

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
}

/// What a list holds (D42).
public enum ListKind: String, CaseIterable, Sendable, Codable {
    /// Things to do, usually with dates: the default.
    case tasks
    /// Things to check off with no dates (groceries, packing, gift ideas): kept out of the agenda's Unscheduled tray
    /// and completion history, and checked items stay in the list until unchecked or cleared.
    case checklist
}

extension TaskList {
    public var listKind: ListKind {
        get { ListKind(rawValue: kind) ?? .tasks }
        set { kind = newValue.rawValue }
    }

    public var isChecklist: Bool { listKind == .checklist }
}

// The current schema's types. A new version adds its new types here and keeps these pointing at the latest.
public typealias Folder = SchemaV3.Folder
public typealias TaskList = SchemaV3.TaskList
public typealias Tag = SchemaV3.Tag
public typealias TodoTask = SchemaV3.TodoTask
public typealias Subtask = SchemaV3.Subtask
public typealias DismissedEvent = SchemaV1.DismissedEvent
public typealias Completion = SchemaV2.Completion

/// The schema the app runs on.
public typealias CurrentSchema = SchemaV3

/// Migration plan: every version, oldest first, with a stage between each pair. V1 → V2 adds an entity and V2 → V3
/// adds an attribute with a default, so both are lightweight.
public enum DaylineMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self] }
    public static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
        ]
    }
}
