import DaylineParsing
import DaylineRecurrence
import DaylineWire
import Foundation

/// What assistants can do with an account's tasks over MCP (D45 verbs, PROJECT.md §9), on the account's merged
/// records. Pure: the caller gives the records, the time and the time zone, and stores the result.
///
/// The rules match the apps': quick-add text goes through `QuickAddParser`, completing a repeating task advances it
/// with `RecurrenceEngine.step` (subtasks reset when that setting is on), the logical day follows the account's
/// "end of day" hour, and search uses the D37 syntax (`SearchQuery`).
public struct AssistantTasks {
    public var export: DaylineExport
    public let now: Date
    public let calendar: Calendar

    /// Setting keys, as the apps store them (`SettingsKey` in DaylineCore, which the server can't import).
    enum Key {
        static let dayEndsAtHour = "dayEndsAtHour"
        static let weekStart = "weekStart"
        static let resetSubtasksOnRepeat = "resetSubtasksOnRepeat"
        static let defaultPriority = "defaultPriority"
    }

    public init(export: DaylineExport, now: Date, timeZone: TimeZone) {
        self.export = export
        self.now = now
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if case .int(let start) = export.settings[Key.weekStart], (1...7).contains(start) {
            calendar.firstWeekday = start
        }
        self.calendar = calendar
    }

    var dayEndsAtHour: Int {
        if case .int(let hour) = export.settings[Key.dayEndsAtHour], (0...23).contains(hour) { return hour }
        return LogicalDay.defaultDayEndsAtHour
    }

    public var today: LocalDay { LogicalDay.today(now: now, calendar: calendar, dayEndsAtHour: dayEndsAtHour) }

    // MARK: Reading

    public enum View: String, CaseIterable, Sendable {
        case today, overdue, upcoming, inbox, all, completed
    }

    /// Open tasks in a view (or completed ones), optionally in one list, in due order.
    public func tasks(in view: View, list: String? = nil) throws -> [TaskRecord] {
        let listID = try list.map { try self.list(named: $0).id }
        let today = today
        return export.tasks.filter { task in
            if let listID, task.listID != listID { return false }
            let due = task.dueDay.flatMap(LocalDay.init)
            switch view {
            case .completed: return task.isCompleted
            case _ where task.isCompleted: return false
            case .today: return due.map { $0 <= today } ?? false
            case .overdue: return due.map { $0 < today } ?? false
            case .upcoming: return due.map { $0 > today && $0 <= today.adding(days: 14) } ?? false
            case .inbox: return task.listID == nil
            case .all: return true
            }
        }
        .sorted(by: Self.dueOrder)
    }

    /// The D37 search syntax: words, `#list`, `@tag`, `!3`, `due:today`, `is:done` and so on.
    public func search(_ text: String) -> [TaskRecord] {
        let query = SearchQuery(text)
        let today = today
        return export.tasks.filter { task in
            if query.isDone == nil, task.isCompleted { return false }
            return query.matches(facts(task), today: today)
        }
        .sorted(by: Self.dueOrder)
    }

    func facts(_ task: TaskRecord) -> SearchQuery.Facts {
        SearchQuery.Facts(
            title: task.title, notes: task.notes, listName: listName(task.listID), tagNames: tagNames(task.tagIDs),
            priority: task.priority, isCompleted: task.isCompleted, isRepeating: task.recurrence != nil,
            dueDay: task.dueDay.flatMap(LocalDay.init))
    }

    static func dueOrder(_ a: TaskRecord, _ b: TaskRecord) -> Bool {
        switch (a.dueDay, b.dueDay) {
        case (let x?, let y?) where x != y: return x < y
        case (nil, _?): return false
        case (_?, nil): return true
        default:
            if (a.dueMinute ?? -1) != (b.dueMinute ?? -1) { return (a.dueMinute ?? -1) < (b.dueMinute ?? -1) }
            return a.priority != b.priority ? a.priority > b.priority : a.sortOrder < b.sortOrder
        }
    }

    // MARK: Writing

    /// A task from quick-add text ("Call mom tomorrow 5pm #Family !2"). An unknown `#list` or `@tag` is created,
    /// as in the apps. `list` puts it in that list when the text names none.
    public mutating func add(_ text: String, list: String? = nil) throws -> TaskRecord {
        let context = ParserContext(
            now: now, calendar: calendar, weekStart: Weekday(rawValue: calendar.firstWeekday),
            dayEndsAtHour: dayEndsAtHour, knownListNames: export.lists.filter { !$0.isArchived }.map(\.name))
        let parsed = QuickAddParser.parse(text, context: context)
        let title = NameNormalization.clean(parsed.title)
        guard !title.isEmpty else { throw AssistantError.invalid("The task needs a title.") }

        var listID: UUID?
        if let name = parsed.listName {
            listID = try? self.list(named: name).id
            if listID == nil { listID = createList(named: name).id }
        } else if let list {
            listID = try self.list(named: list).id
        }
        var defaultPriority = 0
        if case .int(let value) = export.settings[Key.defaultPriority], (0...3).contains(value) {
            defaultPriority = value
        }
        let task = TaskRecord(
            id: UUID(), title: title, priority: parsed.priority?.rawValue ?? defaultPriority,
            dueDay: parsed.dueDay?.description, dueMinute: parsed.dueMinute,
            durationMinutes: parsed.dueMinute == nil ? nil : parsed.durationMinutes, recurrence: parsed.recurrence,
            listID: listID, tagIDs: parsed.tagNames.map { tag(named: $0, create: true)!.id },
            sortOrder: endSortOrder(in: listID), createdAt: now, updatedAt: now)
        export.tasks.append(task)
        return task
    }

    /// Completes a task. A repeating one moves to its next occurrence and stays open, as in the apps.
    public mutating func complete(_ id: UUID) throws -> TaskRecord {
        let index = try taskIndex(id)
        var task = export.tasks[index]
        guard !task.isCompleted else { return task }
        let isChecklist = export.lists.first { $0.id == task.listID }?.kind == "checklist"
        if !isChecklist {
            export.completions.append(
                CompletionRecord(
                    id: UUID(), taskID: task.id, title: task.title, listID: task.listID, completedAt: now,
                    wasRepeating: task.recurrence != nil))
        }
        var advanced = false
        if let rule = task.recurrence {
            let step = RecurrenceEngine.step(
                dueDay: task.dueDay.flatMap(LocalDay.init), rule: rule, today: today, calendar: calendar)
            if case .next(let day, let nextRule) = step {
                task.dueDay = day.description
                task.recurrence = nextRule
                advanced = true
                if export.settings[Key.resetSubtasksOnRepeat] != .bool(false) {
                    for i in task.subtasks.indices { task.subtasks[i].isCompleted = false }
                }
            }
        }
        if !advanced {
            task.isCompleted = true
            task.completedAt = now
        }
        task.updatedAt = now
        export.tasks[index] = task
        return task
    }

    /// Moves a task to a day (and time) written as in quick add: "tomorrow", "fri 3pm", "dec 24". "none" clears it.
    public mutating func reschedule(_ id: UUID, to when: String) throws -> TaskRecord {
        let index = try taskIndex(id)
        let trimmed = when.trimmingCharacters(in: .whitespaces).lowercased()
        if ["none", "no date", "clear", "someday", ""].contains(trimmed) {
            export.tasks[index].dueDay = nil
            export.tasks[index].dueMinute = nil
            export.tasks[index].durationMinutes = nil
        } else {
            let context = ParserContext(
                now: now, calendar: calendar, weekStart: Weekday(rawValue: calendar.firstWeekday),
                dayEndsAtHour: dayEndsAtHour)
            let parsed = QuickAddParser.parse("x \(when)", context: context)
            guard parsed.dueDay != nil || parsed.dueMinute != nil else {
                throw AssistantError.invalid("Couldn't read a date in \"\(when)\". Try \"tomorrow\" or \"fri 3pm\".")
            }
            let day = parsed.dueDay ?? export.tasks[index].dueDay.flatMap(LocalDay.init) ?? today
            export.tasks[index].dueDay = day.description
            if let minute = parsed.dueMinute {
                export.tasks[index].dueMinute = minute
                export.tasks[index].durationMinutes = parsed.durationMinutes ?? export.tasks[index].durationMinutes
            }
        }
        export.tasks[index].updatedAt = now
        return export.tasks[index]
    }

    /// Moves a task to an existing list, or to the Inbox for "inbox".
    public mutating func move(_ id: UUID, to list: String) throws -> TaskRecord {
        let index = try taskIndex(id)
        let listID = NameNormalization.key(list) == "inbox" ? nil : try self.list(named: list).id
        if export.tasks[index].listID != listID {
            export.tasks[index].listID = listID
            export.tasks[index].sortOrder = endSortOrder(in: listID)
            export.tasks[index].updatedAt = now
        }
        return export.tasks[index]
    }

    public static let priorities = ["none": 0, "low": 1, "medium": 2, "high": 3]

    public mutating func setPriority(_ id: UUID, _ name: String) throws -> TaskRecord {
        let index = try taskIndex(id)
        guard let level = Self.priorities[name.lowercased()] else {
            throw AssistantError.invalid("Priority is none, low, medium or high.")
        }
        export.tasks[index].priority = level
        export.tasks[index].updatedAt = now
        return export.tasks[index]
    }

    /// Adds a tag (creating it if it's new) or removes one.
    public mutating func tag(_ id: UUID, _ name: String, remove: Bool) throws -> TaskRecord {
        let index = try taskIndex(id)
        guard let tag = tag(named: name, create: !remove) else { return export.tasks[index] }
        var ids = export.tasks[index].tagIDs
        if remove { ids.removeAll { $0 == tag.id } } else if !ids.contains(tag.id) { ids.append(tag.id) }
        if ids != export.tasks[index].tagIDs {
            export.tasks[index].tagIDs = ids
            export.tasks[index].updatedAt = now
        }
        return export.tasks[index]
    }

    // MARK: Lookup

    public func task(_ id: UUID) throws -> TaskRecord { export.tasks[try taskIndex(id)] }

    func taskIndex(_ id: UUID) throws -> Int {
        guard let index = export.tasks.firstIndex(where: { $0.id == id }) else {
            throw AssistantError.notFound("No task with id \(id.uuidString).")
        }
        return index
    }

    /// An unarchived list by name: exact match (ignoring case, accents and a leading emoji), else a unique prefix.
    func list(named name: String) throws -> ListRecord {
        let wanted = NameNormalization.key(NameIcon.split(name).title)
        let lists = export.lists.filter { !$0.isArchived }
        let key = { (list: ListRecord) in NameNormalization.key(NameIcon.split(list.name).title) }
        if let exact = lists.first(where: { key($0) == wanted }) { return exact }
        let prefixed = lists.filter { key($0).hasPrefix(wanted) }
        if prefixed.count == 1 { return prefixed[0] }
        throw AssistantError.notFound("No list called \"\(name)\". Use list_lists to see the lists.")
    }

    mutating func tag(named raw: String, create: Bool) -> TagRecord? {
        var name = NameNormalization.clean(raw)
        while name.hasPrefix("@") { name.removeFirst() }
        name = NameNormalization.clean(name)
        guard !name.isEmpty else { return nil }
        let key = NameNormalization.key(name)
        if let tag = export.tags.first(where: { NameNormalization.key($0.name) == key }) { return tag }
        guard create else { return nil }
        let tag = TagRecord(id: UUID(), name: name, sortOrder: (export.tags.map(\.sortOrder).max() ?? 0) + 1)
        export.tags.append(tag)
        return tag
    }

    mutating func createList(named raw: String) -> ListRecord {
        let list = ListRecord(
            id: UUID(), name: NameNormalization.clean(raw), sortOrder: (export.lists.map(\.sortOrder).max() ?? 0) + 1,
            createdAt: now, updatedAt: now)
        export.lists.append(list)
        return list
    }

    func endSortOrder(in listID: UUID?) -> Double {
        (export.tasks.filter { $0.listID == listID }.map(\.sortOrder).max() ?? 0) + 1
    }

    func listName(_ id: UUID?) -> String? { id.flatMap { id in export.lists.first { $0.id == id }?.name } }

    func tagNames(_ ids: [UUID]) -> [String] {
        ids.compactMap { id in export.tags.first { $0.id == id }?.name }
    }
}

public enum AssistantError: Error, Equatable, CustomStringConvertible {
    case invalid(String)
    case notFound(String)
    case forbidden(String)

    public var description: String {
        switch self {
        case .invalid(let message), .notFound(let message), .forbidden(let message): message
        }
    }
}
