import AppIntents
import CoreSpotlight
import DaylineCore
import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit

// App Intents (PROJECT.md §5.10, D31, D45): entities for Shortcuts pickers, Spotlight and Siri, and the actions
// widgets, Siri and Shortcuts run. Every write goes through `TaskRepository`, so the app's rules apply.

// MARK: - Entities

struct TaskEntity: IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Task"
    static let defaultQuery = TaskEntityQuery()

    let id: UUID
    /// Due text and list, for the subtitle ("Tomorrow 5 PM · Work").
    let detail: String

    // Properties Shortcuts can read ("Get Details of Task", filters) and pass to "Use Model".
    @Property(title: "Title") var title: String
    @Property(title: "Notes") var notes: String
    /// The due day at the due time, or at midnight for an all-day task (see `hasDueTime`).
    @Property(title: "Due Date") var dueDate: Date?
    @Property(title: "Has Due Time") var hasDueTime: Bool
    @Property(title: "List") var listName: String?
    @Property(title: "Tags") var tagNames: [String]
    @Property(title: "Priority") var priority: TaskPriority
    @Property(title: "Repeats") var isRepeating: Bool
    @Property(title: "Is Completed") var isCompleted: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: detail.isEmpty ? nil : "\(detail)")
    }

    /// Spotlight's copy: absolute dates only, since the index outlives "today".
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.contentDescription = [listName, notes.isEmpty ? nil : notes].compactMap { $0 }
            .joined(separator: " · ")
        attributes.dueDate = dueDate
        attributes.keywords = tagNames + [listName].compactMap { $0 }
        return attributes
    }

    @MainActor
    init(_ task: TodoTask) {
        self.init(task, today: SharedStore.today, calendar: SharedStore.calendar)
    }

    /// For many tasks at once (Spotlight indexing): `SharedStore.today` and `.calendar` read the settings each time.
    @MainActor
    init(_ task: TodoTask, today: LocalDay, calendar: Calendar) {
        let listTitle = task.list.map { NameIcon.split($0.name).title }
        id = task.id
        detail = [DueText.summary(for: task, today: today, calendar: calendar), listTitle]
            .compactMap { $0 }.joined(separator: " · ")
        title = task.title
        notes = task.notesMarkdown
        dueDate = task.dueLocalDay.map { $0.date(at: task.dueTime ?? TimeOfDay(hour: 0)!, in: calendar) }
        hasDueTime = task.dueTime != nil
        listName = listTitle
        tagNames = task.orderedTags.map(\.name)
        priority = TaskPriority(task.priorityLevel)
        isRepeating = task.isRepeating
        isCompleted = task.isCompleted
    }

    /// A placeholder carrying only the ID (the widget's checkbox); `perform` refetches the task.
    init(id: UUID, title: String, detail: String = "") {
        self.id = id
        self.detail = detail
        self.title = title
        notes = ""
        dueDate = nil
        hasDueTime = false
        listName = nil
        tagNames = []
        priority = .none
        isRepeating = false
        isCompleted = false
    }
}

struct TaskEntityQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TaskEntity] {
        let ids = identifiers
        return try SharedStore.container.mainContext
            .fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { ids.contains($0.id) }))
            .map(TaskEntity.init)
    }

    /// Open tasks due today or overdue, then the rest of the Inbox.
    @MainActor
    func suggestedEntities() async throws -> [TaskEntity] {
        let context = SharedStore.container.mainContext
        let due = try context.fetch(TaskQueries.today(SharedStore.today))
        let inbox = try context.fetch(TaskQueries.inbox())
        var seen = Set<UUID>()
        return (due + inbox).filter { seen.insert($0.id).inserted }.prefix(50).map(TaskEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [TaskEntity] {
        let open = try SharedStore.container.mainContext.fetch(TaskQueries.allOpen())
        return TaskSearch.filter(open, query: string, today: SharedStore.today).prefix(50).map(TaskEntity.init)
    }
}

struct ListEntity: IndexedEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static let defaultQuery = ListEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = name
        attributes.contentDescription = String(localized: "Dayline list")
        return attributes
    }
}

struct ListEntityQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ListEntity] {
        try all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ListEntity] { try all() }

    @MainActor
    func entities(matching string: String) async throws -> [ListEntity] {
        try all().filter { TaskSearch.matches(title: $0.name, notes: "", query: string) }
    }

    @MainActor
    private func all() throws -> [ListEntity] {
        try SharedStore.container.mainContext
            .fetch(
                FetchDescriptor<TaskList>(
                    predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.sortOrder)])
            )
            .map { ListEntity(id: $0.id, name: $0.name) }
    }
}

struct TagEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tag"
    static let defaultQuery = TagEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "@\(name)") }
}

struct TagEntityQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TagEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [TagEntity] {
        try SharedStore.container.mainContext
            .fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.sortOrder)]))
            .map { TagEntity(id: $0.id, name: $0.name) }
    }

    /// "work" and "@work" both find @work.
    @MainActor
    func entities(matching string: String) async throws -> [TagEntity] {
        let query = string.hasPrefix("@") ? String(string.dropFirst()) : string
        return try await suggestedEntities().filter { TaskSearch.matches(title: $0.name, notes: "", query: query) }
    }
}

/// `Priority` for Shortcuts and Siri ("set priority to high").
enum TaskPriority: String, AppEnum {
    case none, low, medium, high

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Priority"
    static let caseDisplayRepresentations: [TaskPriority: DisplayRepresentation] = [
        .none: "None", .low: "Low", .medium: "Medium", .high: "High",
    ]

    init(_ priority: Priority) {
        self =
            switch priority {
            case .none: .none
            case .low: .low
            case .medium: .medium
            case .high: .high
            }
    }

    /// Lowercase, for dialogs ("now high priority"). `.none` reads as "no".
    var label: String {
        switch self {
        case .none: String(localized: "no")
        case .low: String(localized: "low")
        case .medium: String(localized: "medium")
        case .high: String(localized: "high")
        }
    }

    var priority: Priority {
        switch self {
        case .none: .none
        case .low: .low
        case .medium: .medium
        case .high: .high
        }
    }
}

enum DaylineIntentError: Error, CustomLocalizedStringResourceConvertible {
    case taskNotFound, listNotFound, tagNotFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .taskNotFound: "That task no longer exists."
        case .listNotFound: "That list no longer exists."
        case .tagNotFound: "That tag no longer exists."
        }
    }
}

extension SharedStore {
    static func task(_ id: UUID) throws -> TodoTask {
        let match = try container.mainContext.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id }))
        guard let task = match.first else { throw DaylineIntentError.taskNotFound }
        return task
    }

    static func list(_ id: UUID) throws -> TaskList {
        let match = try container.mainContext.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == id }))
        guard let list = match.first else { throw DaylineIntentError.listNotFound }
        return list
    }

    static func tag(_ id: UUID) throws -> Tag {
        let match = try container.mainContext.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id }))
        guard let tag = match.first else { throw DaylineIntentError.tagNotFound }
        return tag
    }
}

/// Side effects every write intent shares.
enum IntentEffects {
    /// Requests are named `task-<uuid>-<offset>` and snoozes `snooze-<uuid>-…` (NotificationPlanner). Outside the
    /// app nothing reschedules them, so a task whose date changed drops its pending reminders now; the app
    /// schedules the new ones when it's next active (or right away, if the intent ran in the app's process).
    static func removePendingReminders(for id: UUID) async {
        let center = UNUserNotificationCenter.current()
        let prefixes = ["task-\(id.uuidString)", "snooze-\(id.uuidString)"]
        let ids = await center.pendingNotificationRequests().map(\.identifier)
            .filter { identifier in prefixes.contains { identifier.hasPrefix($0) } }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Spoken/shown summary of a task list: "Nothing…", "One task: …", "3 tasks: a, b and c."
    static func dialog(for entities: [TaskEntity], empty: IntentDialog) -> IntentDialog {
        switch entities.count {
        case 0: empty
        case 1: "One task: \(entities[0].title)."
        default: "\(entities.count) tasks: \(entities.prefix(5).map(\.title).formatted(.list(type: .and)))."
        }
    }

    /// Results handed back to Shortcuts stay a manageable size.
    static let resultLimit = 100
}

// MARK: - Actions

/// Completes (or reopens) a task. Widgets run it in place; repeating tasks advance to their next date.
struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let description = IntentDescription("Marks a Dayline task as done. A repeating task moves to its next date.")

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity

    static var parameterSummary: some ParameterSummary { Summary("Complete \(\.$task)") }

    init() {}
    init(task: TaskEntity) { self.task = task }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let repository = SharedStore.tasks()
        let id = task.id
        guard
            let model = try repository.context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id }))
                .first
        else { return .result(dialog: "That task no longer exists.") }
        // Complete only: a stale widget showing a task finished elsewhere must not reopen it.
        guard !model.isCompleted else { return .result(dialog: "“\(model.title)” is already done.") }
        try repository.complete(model)
        WidgetCenter.shared.reloadAllTimelines()
        // A repeating task's next reminders are scheduled when the app is next active.
        await IntentEffects.removePendingReminders(for: id)
        if model.isCompleted { return .result(dialog: "Completed “\(model.title)”.") }
        let when = model.dueLocalDay.map { DueText.day($0, today: SharedStore.today, calendar: SharedStore.calendar) }
        return .result(dialog: "Done. “\(model.title)” is next due \(when ?? "later").")
    }
}

/// "Add a task in Dayline": the quick-add grammar, so "call mom tomorrow 5pm #Family" sets everything.
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription(
        "Adds a task to Dayline. Dates, times, repeats, #lists, @tags and !priorities in the text are understood.")

    @Parameter(title: "Task", requestValueDialog: "What's the task?") var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to Dayline") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let settings = SharedStore.settings
        let context = ParserContext(
            now: Date(), calendar: SharedStore.calendar, locale: .autoupdatingCurrent,
            dayEndsAtHour: settings.dayEndsAtHour)
        guard
            let task = try AddTaskAction.add(
                text, context: context, tasks: SharedStore.tasks(), organization: SharedStore.organization(),
                settings: settings)
        else { throw $text.needsValueError("The task needs a title.") }
        WidgetCenter.shared.reloadAllTimelines()
        let entity = TaskEntity(task)
        let summary = entity.detail.isEmpty ? "" : " (\(entity.detail))"
        return .result(value: entity, dialog: "Added “\(task.title)”\(summary).")
    }
}

/// Moves a task to another day, keeping its time of day.
struct RescheduleTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Reschedule Task"
    static let description = IntentDescription(
        "Moves a Dayline task to another day. A task with a time keeps it; only the day changes.")

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity
    @Parameter(title: "Date", requestValueDialog: "To which day?") var date: Date

    static var parameterSummary: some ParameterSummary { Summary("Reschedule \(\.$task) to \(\.$date)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let model = try SharedStore.task(task.id)
        let calendar = SharedStore.calendar
        let day = LocalDay(date, calendar: calendar)
        try SharedStore.tasks().schedule([model], on: day)
        WidgetCenter.shared.reloadAllTimelines()
        await IntentEffects.removePendingReminders(for: model.id)
        let entity = TaskEntity(model)
        let when = DueText.day(day, today: SharedStore.today, calendar: calendar)
        return .result(value: entity, dialog: "Moved “\(model.title)” to \(when).")
    }
}

/// Moves a task to a list, or to the Inbox.
struct MoveTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Move Task to List"
    static let description = IntentDescription(
        "Moves a Dayline task to another list. Leave the list empty for the Inbox.")

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity
    @Parameter(title: "List", description: "Leave empty for the Inbox.") var list: ListEntity?

    static var parameterSummary: some ParameterSummary { Summary("Move \(\.$task) to \(\.$list)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let model = try SharedStore.task(task.id)
        let target = try list.map { try SharedStore.list($0.id) }
        try SharedStore.tasks().move(model, to: target)
        WidgetCenter.shared.reloadAllTimelines()
        let name = target.map { NameIcon.split($0.name).title } ?? String(localized: "Inbox")
        return .result(value: TaskEntity(model), dialog: "Moved “\(model.title)” to \(name).")
    }
}

struct SetPriorityIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Task Priority"
    static let description = IntentDescription("Sets a Dayline task's priority.")

    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity
    @Parameter(title: "Priority", requestValueDialog: "Which priority?") var priority: TaskPriority

    static var parameterSummary: some ParameterSummary { Summary("Set priority of \(\.$task) to \(\.$priority)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let model = try SharedStore.task(task.id)
        try SharedStore.tasks().setPriority([model], to: priority.priority)
        WidgetCenter.shared.reloadAllTimelines()
        let dialog: IntentDialog =
            priority == .none
            ? "Cleared the priority of “\(model.title)”."
            : "“\(model.title)” is now \(priority.label) priority."
        return .result(value: TaskEntity(model), dialog: dialog)
    }
}

/// Adds a tag. Separate from removing (not a toggle), so running it twice is harmless.
struct AddTagIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Tag to Task"
    static let description = IntentDescription("Tags a Dayline task.")

    @Parameter(title: "Tag", requestValueDialog: "Which tag?") var tag: TagEntity
    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$tag) to \(\.$task)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let model = try SharedStore.task(task.id)
        try SharedStore.tasks().setTag(try SharedStore.tag(tag.id), on: [model], present: true)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(value: TaskEntity(model), dialog: "Tagged “\(model.title)” @\(tag.name).")
    }
}

struct RemoveTagIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove Tag from Task"
    static let description = IntentDescription("Removes a tag from a Dayline task.")

    @Parameter(title: "Tag", requestValueDialog: "Which tag?") var tag: TagEntity
    @Parameter(title: "Task", requestValueDialog: "Which task?") var task: TaskEntity

    static var parameterSummary: some ParameterSummary { Summary("Remove \(\.$tag) from \(\.$task)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<TaskEntity> & ProvidesDialog {
        let model = try SharedStore.task(task.id)
        try SharedStore.tasks().setTag(try SharedStore.tag(tag.id), on: [model], present: false)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(value: TaskEntity(model), dialog: "Removed @\(tag.name) from “\(model.title)”.")
    }
}

/// Opens Dayline straight into Quick Add, to type a task. (For speaking one, use Add Task.)
struct NewTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "New Task"
    static let description = IntentDescription(
        "Opens Dayline's quick add, ready to type. Good for the Action button or a Control Center control.")
    /// Run from a control or the Action button, Dayline comes forward first, then Quick Add opens.
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(DeepLink.newTask.url))
    }
}

/// Opens a list in Dayline.
struct OpenListIntent: AppIntent {
    static let title: LocalizedStringResource = "Open List"
    static let description = IntentDescription("Opens a Dayline list.")

    @Parameter(title: "List") var list: ListEntity

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(DeepLink.list(list.id).url))
    }
}

/// What Spotlight runs when a list result is tapped. Hidden from Shortcuts: Open List is the visible one (its
/// parameter is `list`, not `target`, and renaming it would break saved shortcuts).
struct OpenListEntityIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open List"
    static let isDiscoverable = false

    @Parameter(title: "List") var target: ListEntity

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(DeepLink.list(target.id).url))
    }
}

/// Opens a task in Dayline. Also what Spotlight runs when a task result is tapped.
struct OpenTaskIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Task"
    static let description = IntentDescription("Opens a Dayline task.")

    @Parameter(title: "Task") var target: TaskEntity

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(DeepLink.task(target.id).url))
    }
}

// MARK: - Queries

/// "What's on my Dayline today": open tasks due today or overdue.
struct GetTodayTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Tasks"
    static let description = IntentDescription("Returns the open Dayline tasks due today, overdue ones included.")

    @MainActor
    func perform() async throws -> some ReturnsValue<[TaskEntity]> & ProvidesDialog {
        let tasks = try SharedStore.container.mainContext.fetch(TaskQueries.today(SharedStore.today))
        let entities = tasks.map(TaskEntity.init)
        return .result(value: entities, dialog: IntentEffects.dialog(for: entities, empty: "Nothing's due today."))
    }
}

struct GetOverdueTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Overdue Tasks"
    static let description = IntentDescription("Returns the open Dayline tasks due before today.")

    @MainActor
    func perform() async throws -> some ReturnsValue<[TaskEntity]> & ProvidesDialog {
        let tasks = try SharedStore.container.mainContext.fetch(TaskQueries.overdue(SharedStore.today))
        let entities = tasks.prefix(IntentEffects.resultLimit).map(TaskEntity.init)
        return .result(value: entities, dialog: IntentEffects.dialog(for: entities, empty: "Nothing's overdue."))
    }
}

/// The open tasks in a list, or in the Inbox.
struct GetListTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Tasks in List"
    static let description = IntentDescription(
        "Returns the open tasks in a Dayline list, in the list's order. Leave the list empty for the Inbox.")

    @Parameter(title: "List", description: "Leave empty for the Inbox.") var list: ListEntity?

    static var parameterSummary: some ParameterSummary { Summary("Get tasks in \(\.$list)") }

    @MainActor
    func perform() async throws -> some ReturnsValue<[TaskEntity]> & ProvidesDialog {
        let descriptor = list.map { TaskQueries.tasks(inListWithID: $0.id) } ?? TaskQueries.inbox()
        let tasks = try SharedStore.container.mainContext.fetch(descriptor)
        let entities = tasks.prefix(IntentEffects.resultLimit).map(TaskEntity.init)
        let name = list?.name ?? String(localized: "Inbox")
        return .result(value: entities, dialog: IntentEffects.dialog(for: entities, empty: "\(name) is empty."))
    }
}

/// Search with the same syntax as the app's search field (D37): words, #list, @tag, !priority, due:…, is:done.
struct SearchTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Tasks"
    static let description = IntentDescription(
        "Finds Dayline tasks by title or notes. Understands #list, @tag, !high, due:today/tomorrow/overdue/week and "
            + "is:done, as in the app's search field.")

    @Parameter(title: "Search", requestValueDialog: "What are you looking for?") var query: String
    @Parameter(title: "Include Completed", default: false) var includeCompleted: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Search tasks for \(\.$query)") { \.$includeCompleted }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<[TaskEntity]> & ProvidesDialog {
        let descriptor =
            includeCompleted ? FetchDescriptor<TodoTask>(sortBy: TaskQueries.dueOrder) : TaskQueries.allOpen()
        let tasks = try SharedStore.container.mainContext.fetch(descriptor)
        let matches = TaskSearch.filter(tasks, query: query, today: SharedStore.today)
        let entities = matches.prefix(IntentEffects.resultLimit).map(TaskEntity.init)
        return .result(value: entities, dialog: IntentEffects.dialog(for: entities, empty: "No tasks match."))
    }
}

// MARK: - Widgets

/// The Today and Upcoming widgets' settings.
struct TaskWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tasks"
    static let description = IntentDescription("Show every task, or only a list or a tag.")

    @Parameter(title: "List") var list: ListEntity?
    @Parameter(title: "Tag") var tag: TagEntity?

    var filter: WidgetFilter {
        if let list { return .list(list.id) }
        if let tag { return .tag(tag.id) }
        return .all
    }

    var filterName: String? { list?.name ?? tag.map { "@\($0.name)" } }
}
