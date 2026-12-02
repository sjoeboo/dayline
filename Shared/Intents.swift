import AppIntents
import DaylineCore
import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import UserNotifications
import WidgetKit

// App Intents (PROJECT.md §5.10, D31): entities for Shortcuts pickers, and the actions widgets and Siri run.

struct TaskEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Task"
    static let defaultQuery = TaskEntityQuery()

    let id: UUID
    let title: String
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: detail.isEmpty ? nil : "\(detail)")
    }

    @MainActor
    init(_ task: TodoTask) {
        id = task.id
        title = task.title
        let today = SharedStore.today
        detail = [
            DueText.summary(for: task, today: today, calendar: SharedStore.calendar),
            task.list.map { NameIcon.split($0.name).title },
        ].compactMap { $0 }.joined(separator: " · ")
    }

    init(id: UUID, title: String, detail: String = "") {
        self.id = id
        self.title = title
        self.detail = detail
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
        let open = try SharedStore.container.mainContext
            .fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { !$0.isCompleted }))
        return TaskSearch.filter(open, query: string, today: SharedStore.today).prefix(50).map(TaskEntity.init)
    }
}

struct ListEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static let defaultQuery = ListEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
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

struct TagEntityQuery: EntityQuery {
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
        // This runs outside the app, whose scheduler won't notice; drop the task's pending reminders now. A repeating
        // task's next reminders are scheduled when the app is next active.
        await Self.removePendingReminders(for: id)
        if model.isCompleted { return .result(dialog: "Completed “\(model.title)”.") }
        let when = model.dueLocalDay.map { DueText.day($0, today: SharedStore.today, calendar: SharedStore.calendar) }
        return .result(dialog: "Done. “\(model.title)” is next due \(when ?? "later").")
    }

    /// Requests are named `task-<uuid>-<offset>` and snoozes `snooze-<uuid>-…` (NotificationPlanner).
    private static func removePendingReminders(for id: UUID) async {
        let center = UNUserNotificationCenter.current()
        let prefixes = ["task-\(id.uuidString)", "snooze-\(id.uuidString)"]
        let ids = await center.pendingNotificationRequests().map(\.identifier)
            .filter { identifier in prefixes.contains { identifier.hasPrefix($0) } }
        center.removePendingNotificationRequests(withIdentifiers: ids)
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

/// "What's on my Dayline today": open tasks due today or overdue.
struct GetTodayTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's Tasks"
    static let description = IntentDescription("Returns the open Dayline tasks due today, overdue ones included.")

    @MainActor
    func perform() async throws -> some ReturnsValue<[TaskEntity]> & ProvidesDialog {
        let tasks = try SharedStore.container.mainContext.fetch(TaskQueries.today(SharedStore.today))
        let entities = tasks.map(TaskEntity.init)
        let dialog: IntentDialog =
            switch entities.count {
            case 0: "Nothing's due today."
            case 1: "One task: \(entities[0].title)."
            default: "\(entities.count) tasks: \(entities.prefix(5).map(\.title).formatted(.list(type: .and)))."
            }
        return .result(value: entities, dialog: dialog)
    }
}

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
