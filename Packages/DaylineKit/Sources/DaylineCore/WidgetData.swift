import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData

// Widgets and App Intents (PROJECT.md §5.10, D31). The pure parts: what a widget shows, and what "add a task" does.

/// A task as a widget shows it.
public struct WidgetTask: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let dueDay: LocalDay
    public let dueMinute: Int?
    public let priority: Priority
    public let listName: String?
    public let listColorHex: String?
    public let isRepeating: Bool

    public init(
        id: UUID, title: String, dueDay: LocalDay, dueMinute: Int? = nil, priority: Priority = .none,
        listName: String? = nil, listColorHex: String? = nil, isRepeating: Bool = false
    ) {
        self.id = id
        self.title = title
        self.dueDay = dueDay
        self.dueMinute = dueMinute
        self.priority = priority
        self.listName = listName
        self.listColorHex = listColorHex
        self.isRepeating = isRepeating
    }

    /// nil for completed or undated tasks.
    public init?(_ task: TodoTask) {
        guard !task.isCompleted, let day = task.dueLocalDay else { return nil }
        self.init(
            id: task.id, title: task.title, dueDay: day, dueMinute: task.dueMinute, priority: task.priorityLevel,
            listName: task.list.map { NameIcon.split($0.name).title }, listColorHex: task.list?.colorHex,
            isRepeating: task.isRepeating)
    }
}

/// Which tasks a widget shows (its configuration).
public enum WidgetFilter: Hashable, Sendable {
    case all
    case list(UUID)
    case tag(UUID)
}

public enum WidgetData {
    /// Fits `items` into `lines` rows: all of them when they fit, otherwise one row fewer and a "+N more" count in
    /// the freed row, so the widget never shows a cut-off list without saying so.
    public static func fit<Item>(_ items: [Item], lines: Int) -> (shown: [Item], more: Int) {
        guard lines > 0 else { return ([], items.count) }
        guard items.count > lines else { return (items, 0) }
        let shown = Array(items.prefix(lines - 1))
        return (shown, items.count - shown.count)
    }

    /// Overdue (oldest first) and due today (all-day first, then by time, then priority).
    public static func today(_ tasks: [WidgetTask], today: LocalDay) -> (overdue: [WidgetTask], today: [WidgetTask]) {
        let ordered = tasks.sorted(by: order)
        return (ordered.filter { $0.dueDay < today }, ordered.filter { $0.dueDay == today })
    }

    /// The next `days` days from `from` that have tasks, in order.
    public static func upcoming(_ tasks: [WidgetTask], from: LocalDay, days: Int = 7) -> [(
        day: LocalDay, tasks: [WidgetTask]
    )] {
        let end = from.adding(days: days)
        let grouped = Dictionary(grouping: tasks.filter { $0.dueDay >= from && $0.dueDay < end }, by: \.dueDay)
        return grouped.keys.sorted().map { ($0, grouped[$0]!.sorted(by: order)) }
    }

    static func order(_ lhs: WidgetTask, _ rhs: WidgetTask) -> Bool {
        (lhs.dueDay, lhs.dueMinute ?? -1, -lhs.priority.rawValue, lhs.title)
            < (rhs.dueDay, rhs.dueMinute ?? -1, -rhs.priority.rawValue, rhs.title)
    }

    /// Open, dated tasks up to `through` that match `filter`.
    @MainActor
    public static func fetch(_ context: ModelContext, filter: WidgetFilter, through: LocalDay) throws -> [WidgetTask] {
        let end = through.string
        let tasks = try context.fetch(
            FetchDescriptor<TodoTask>(
                predicate: #Predicate { !$0.isCompleted && $0.dueDay != nil && ($0.dueDay ?? "") <= end }))
        return tasks.filter { task in
            switch filter {
            case .all: true
            case .list(let id): task.list?.id == id
            case .tag(let id): (task.tags ?? []).contains { $0.id == id }
            }
        }
        .compactMap(WidgetTask.init)
    }
}

/// "Add a task in Dayline" (Shortcuts, Siri): the quick-add grammar, minus the UI.
public enum AddTaskAction {
    /// Parses `text` and creates the task, as the quick-add field would (unknown lists and tags are created).
    @MainActor
    @discardableResult
    public static func add(
        _ text: String, context parserContext: ParserContext, tasks: TaskRepository,
        organization: OrganizationRepository, settings: DaylineSettings = DaylineSettings()
    ) throws -> TodoTask? {
        let lists = try tasks.context.fetch(FetchDescriptor<TaskList>())
        let tags = try tasks.context.fetch(FetchDescriptor<Tag>())
        let catalog = QuickAddCatalog.from(lists: lists, tags: tags)
        var parserContext = parserContext
        parserContext.knownListNames = catalog.lists.map(\.name)
        let parsed = QuickAddParser.parse(text, context: parserContext)
        let placement = NewTaskPlacement(listID: settings.defaultListID, priority: settings.defaultPriority)
        let plan = QuickAddPlan(parsed: parsed, placement: placement, catalog: catalog)
        guard plan.canAdd else { return nil }
        return try plan.add(tasks: tasks, organization: organization).task
    }
}
