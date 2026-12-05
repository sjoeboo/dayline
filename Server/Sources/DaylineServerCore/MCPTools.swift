import DaylineRecurrence
import DaylineWire
import Foundation

/// The tools `/mcp` offers (D45 verbs). Each reads or edits the account's tasks through `ServerStore` and
/// `AssistantTasks`; arguments are checked here. The table is built once and never changes, which is what makes the
/// `[String: Any]` schemas safe to share.
struct MCPTools: @unchecked Sendable {
    struct Call {
        var arguments: [String: Any]
        var auth: Authenticated
        var store: ServerStore

        func string(_ key: String) -> String? {
            (arguments[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }

        func required(_ key: String) throws -> String {
            guard let value = string(key), !value.isEmpty else { throw AssistantError.invalid("`\(key)` is required.") }
            return value
        }

        func taskID() throws -> UUID {
            let raw = try required("task_id")
            guard let id = UUID(uuidString: raw) else { throw AssistantError.invalid("`task_id` isn't a task id.") }
            return id
        }

        func timeZone() throws -> TimeZone {
            guard let name = string("timezone"), !name.isEmpty else { return TimeZone(identifier: "UTC")! }
            guard let zone = TimeZone(identifier: name) else {
                throw AssistantError.invalid("Unknown time zone \(name). Use an IANA name like Europe/London.")
            }
            return zone
        }

        var limit: Int { min(max(arguments["limit"] as? Int ?? 50, 1), 200) }

        /// Reads with the account's tasks.
        func read<R: Sendable>(_ body: @Sendable (AssistantTasks) throws -> R) async throws -> R {
            try await store.readTasks(userID: auth.user.id, timeZone: timeZone(), body)
        }

        /// Edits one task and returns it, with the change's id.
        func edit(_ summary: String, _ body: @Sendable (inout AssistantTasks) throws -> TaskRecord) async throws
            -> [String: Any]
        {
            let (output, changeID) = try await store.editTasks(
                userID: auth.user.id, tokenName: auth.token.name, timeZone: timeZone()
            ) { tasks in
                let task = try body(&tasks)
                return (TaskOutput(task, in: tasks), "\(summary): \(task.title)")
            }
            var result: [String: Any] = ["task": try output.json()]
            result["change_id"] = changeID ?? NSNull()
            return result
        }
    }

    let name: String
    let title: String
    let description: String
    let writes: Bool
    let properties: [String: [String: Any]]
    let required: [String]
    let run: @Sendable (Call) async throws -> Any

    var definition: [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty { schema["required"] = required }
        return [
            "name": name, "title": title, "description": description, "inputSchema": schema,
            "annotations": [
                "readOnlyHint": !writes, "destructiveHint": false, "idempotentHint": !writes, "openWorldHint": false,
            ],
        ]
    }

    // MARK: Schemas

    private static func text(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
    private static var timezone: [String: Any] {
        text("The user's IANA time zone, e.g. America/New_York. Default UTC.")
    }
    private static var taskID: [String: Any] { text("The task's id, from a list or search.") }
    private static var limit: [String: Any] {
        ["type": "integer", "minimum": 1, "maximum": 200, "description": "Default 50."]
    }

    private static func listing(_ tasks: [TaskRecord], in all: AssistantTasks, limit: Int) -> [String: Any] {
        let shown = tasks.prefix(limit).map { (try? TaskOutput($0, in: all).json()) ?? [:] }
        return [
            "today": all.today.description, "server_time": ExportDate.string(all.now), "count": tasks.count,
            "tasks": shown,
        ]
    }

    // MARK: Tools

    static let all: [MCPTools] = [
        listTasks, searchTasks, listLists, addTask, completeTask, rescheduleTask, moveTask, setPriority, tagTask,
        undoChange,
    ]

    private static let listTasks = MCPTools(
        name: "list_tasks", title: "List tasks",
        description:
            "Open tasks in a view: today (due today or earlier), overdue, upcoming (next 14 days), inbox (no list), all; or completed ones. Optionally only one list.",
        writes: false,
        properties: [
            "view": ["type": "string", "enum": AssistantTasks.View.allCases.map(\.rawValue)],
            "list": text("Only this list (by name)."), "timezone": timezone, "limit": limit,
        ],
        required: ["view"],
        run: { (call: Call) async throws -> Any in
            guard let view = call.string("view").flatMap(AssistantTasks.View.init) else {
                throw AssistantError.invalid("`view` is one of \(AssistantTasks.View.allCases.map(\.rawValue)).")
            }
            let list = call.string("list")
            let limit = call.limit
            return try await call.read { (tasks: AssistantTasks) throws -> UncheckedOutput in
                UncheckedOutput(listing(try tasks.tasks(in: view, list: list), in: tasks, limit: limit))
            }.value
        })

    private static let searchTasks = MCPTools(
        name: "search_tasks", title: "Search tasks",
        description:
            "Searches open tasks (add is:done for completed). Words match titles and notes; #list, @tag, !1–!3 (priority), due:today|tomorrow|overdue|week|none, is:repeating narrow it.",
        writes: false,
        properties: ["query": text("For example: dentist due:week @phone"), "timezone": timezone, "limit": limit],
        required: ["query"],
        run: { (call: Call) async throws -> Any in
            let query = try call.required("query")
            let limit = call.limit
            return try await call.read { (tasks: AssistantTasks) throws -> UncheckedOutput in
                UncheckedOutput(listing(tasks.search(query), in: tasks, limit: limit))
            }.value
        })

    private static let listLists = MCPTools(
        name: "list_lists", title: "List lists and tags",
        description: "The user's folders, lists (with open task counts) and tags.", writes: false,
        properties: [:], required: [],
        run: { (call: Call) async throws -> Any in
            try await call.read { (tasks: AssistantTasks) throws -> UncheckedOutput in
                let export = tasks.export
                let lists = export.lists.filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }.map {
                    list -> [String: Any] in
                    let folder = export.folders.first { $0.id == list.folderID }?.name
                    let open = export.tasks.count { $0.listID == list.id && !$0.isCompleted }
                    var text: [String: Any] = ["name": list.name]
                    if let folder { text["folder"] = folder }
                    return ["id": list.id.uuidString, "open_tasks": open, "untrusted_text": text]
                }
                let tags = export.tags.sorted { $0.sortOrder < $1.sortOrder }.map { $0.name }
                let inbox = export.tasks.count { $0.listID == nil && !$0.isCompleted }
                return UncheckedOutput([
                    "inbox_open_tasks": inbox, "lists": lists, "untrusted_text": ["tags": tags],
                ])
            }.value
        })

    private static let addTask = MCPTools(
        name: "add_task", title: "Add a task",
        description:
            "Adds a task from quick-add text, as typed in Dayline: \"Call mom tomorrow 5pm #Family @phone !2 every week\". An unknown #list or @tag is created.",
        writes: true,
        properties: [
            "text": text("The task, with any date, time, repeat, #list, @tag and !priority."),
            "list": text("Put it in this list when the text names none."), "timezone": timezone,
        ],
        required: ["text"],
        run: { (call: Call) async throws -> Any in
            let text = try call.required("text")
            let list = call.string("list")
            return try await call.edit("Added") { (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.add(text, list: list)
            }
        })

    private static let completeTask = MCPTools(
        name: "complete_task", title: "Complete a task",
        description: "Completes a task. A repeating task moves to its next date and stays open.", writes: true,
        properties: ["task_id": taskID, "timezone": timezone], required: ["task_id"],
        run: { (call: Call) async throws -> Any in
            let id = try call.taskID()
            return try await call.edit("Completed") { (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.complete(id)
            }
        })

    private static let rescheduleTask = MCPTools(
        name: "reschedule_task", title: "Reschedule a task",
        description: "Sets a task's date (and time): \"tomorrow\", \"fri 3pm\", \"dec 24\", or \"none\" to clear it.",
        writes: true,
        properties: ["task_id": taskID, "when": text("When, as in quick add."), "timezone": timezone],
        required: ["task_id", "when"],
        run: { (call: Call) async throws -> Any in
            let id = try call.taskID()
            let when = try call.required("when")
            return try await call.edit("Rescheduled") { (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.reschedule(id, to: when)
            }
        })

    private static let moveTask = MCPTools(
        name: "move_task", title: "Move a task",
        description: "Moves a task to another existing list, or to the Inbox with \"inbox\".", writes: true,
        properties: ["task_id": taskID, "list": text("The list's name, or inbox.")],
        required: ["task_id", "list"],
        run: { (call: Call) async throws -> Any in
            let id = try call.taskID()
            let list = try call.required("list")
            return try await call.edit("Moved") { (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.move(id, to: list)
            }
        })

    private static let setPriority = MCPTools(
        name: "set_priority", title: "Set a task's priority", description: "Sets priority: none, low, medium or high.",
        writes: true,
        properties: [
            "task_id": taskID, "priority": ["type": "string", "enum": ["none", "low", "medium", "high"]],
        ],
        required: ["task_id", "priority"],
        run: { (call: Call) async throws -> Any in
            let id = try call.taskID()
            let priority = try call.required("priority")
            return try await call.edit("Changed priority") { (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.setPriority(id, priority)
            }
        })

    private static let tagTask = MCPTools(
        name: "tag_task", title: "Tag a task",
        description: "Adds a tag to a task (creating the tag if it's new), or removes it with remove: true.",
        writes: true,
        properties: [
            "task_id": taskID, "tag": text("The tag's name, with or without @."),
            "remove": ["type": "boolean", "description": "Remove the tag instead."],
        ],
        required: ["task_id", "tag"],
        run: { (call: Call) async throws -> Any in
            let id = try call.taskID()
            let tag = try call.required("tag")
            let remove = call.arguments["remove"] as? Bool ?? false
            return try await call.edit(remove ? "Untagged" : "Tagged") {
                (tasks: inout AssistantTasks) throws -> TaskRecord in
                try tasks.tag(id, tag, remove: remove)
            }
        })

    private static let undoChange = MCPTools(
        name: "undo_change", title: "Undo a change",
        description:
            "Takes back a change this or another assistant made, by its change_id. Fields someone edited since keep their edit.",
        writes: true, properties: ["change_id": text("From the change's result.")], required: ["change_id"],
        run: { (call: Call) async throws -> Any in
            let id = try call.required("change_id")
            guard try await call.store.undoAssistantChange(id: id, userID: call.auth.user.id) else {
                throw AssistantError.notFound("No change \(id) to undo (or it was already undone).")
            }
            return ["undone": id]
        })
}

/// A tool's JSON output, carried out of the store's actor. Built from `JSONSerialization` types only, so it's safe
/// to hand over even though the compiler can't prove it.
struct UncheckedOutput: @unchecked Sendable {
    let value: [String: Any]
    init(_ value: [String: Any]) { self.value = value }
}

/// A task as assistants see it. Text people wrote is under `untrusted_text`.
struct TaskOutput: Codable, Sendable {
    struct Text: Codable, Sendable {
        var title: String
        var notes: String?
        var list: String?
        var tags: [String]?
        var subtasks: [String]?
    }

    var id: String
    var due: String?
    var time: String?
    var durationMinutes: Int?
    var priority: String
    var repeats: String?
    var completed: Bool
    var subtasksDone: Int?
    var untrustedText: Text

    enum CodingKeys: String, CodingKey {
        case id, due, time, priority, repeats, completed
        case durationMinutes = "duration_minutes"
        case subtasksDone = "subtasks_done"
        case untrustedText = "untrusted_text"
    }

    init(_ task: TaskRecord, in tasks: AssistantTasks) {
        id = task.id.uuidString
        due = task.dueDay
        time = task.dueMinute.flatMap { TimeOfDay(minutes: $0) }.map { String(describing: $0) }
        durationMinutes = task.durationMinutes
        priority = AssistantTasks.priorities.first { $0.value == task.priority }?.key ?? "none"
        repeats = task.recurrence.map {
            RecurrenceFormatter.summary(for: $0, anchor: task.dueDay.flatMap(LocalDay.init), calendar: tasks.calendar)
        }
        completed = task.isCompleted
        let subtasks = task.subtasks.sorted { $0.sortOrder < $1.sortOrder }
        subtasksDone = subtasks.isEmpty ? nil : subtasks.count { $0.isCompleted }
        let tags = tasks.tagNames(task.tagIDs)
        untrustedText = Text(
            title: task.title, notes: task.notes.isEmpty ? nil : task.notes, list: tasks.listName(task.listID),
            tags: tags.isEmpty ? nil : tags,
            subtasks: subtasks.isEmpty ? nil : subtasks.map { ($0.isCompleted ? "[x] " : "[ ] ") + $0.title })
    }

    func json() throws -> [String: Any] {
        let data = try JSONEncoder().encode(self)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }
}
