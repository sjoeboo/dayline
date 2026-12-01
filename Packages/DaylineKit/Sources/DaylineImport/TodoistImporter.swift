import DaylineParsing
import DaylineRecurrence
import Foundation

/// Todoist's project CSV (template / "Export as CSV"): one file per project.
///
/// Columns: TYPE, CONTENT, DESCRIPTION, PRIORITY, INDENT, AUTHOR, RESPONSIBLE, DATE, DATE_LANG, TIMEZONE, DURATION,
/// DURATION_UNIT, DEADLINE, DEADLINE_LANG, … (Todoist help: "Import or export a project as a CSV file").
/// - The project becomes a list named after the file; each section becomes its own list, "Project / Section".
/// - PRIORITY is the app's p-number: 1 = p1 = High … 4 = p4 = none. (The API runs the other way; the CSV doesn't.)
/// - INDENT 2+ rows become subtasks of the task above; deeper levels are flattened.
/// - DATE is Todoist's natural-language date, read with the quick-add parser; labels are "@name" inside CONTENT.
/// - `note` rows are comments and are appended to the task's notes.
/// - Dropped: AUTHOR, RESPONSIBLE, DATE_LANG, TIMEZONE, view settings; DEADLINE is kept as a line in the notes.
public struct TodoistImporter: Importer {
    public init() {}
    public var source: ImportSource { .todoist }

    public func plan(_ data: Data, context: ImportContext) throws -> ImportPlan {
        let rows = CSV.rows(try data.utf8Text()).filter { !$0.isBlank }
        guard let headerRow = rows.first else { throw ImportError.empty }
        let header = CSV.Header(headerRow.fields)
        let missing = ["TYPE", "CONTENT"].filter { !header.has($0) }
        guard missing.isEmpty else { throw ImportError.missingColumns(missing) }

        var builder = PlanBuilder(source: .todoist, context: context)
        let projectName = Self.projectName(context.fileName)
        var currentList = builder.list(named: projectName)
        var parentIndex: Int?
        var lastTaskIndex: Int?
        var lastWasSubtask = false
        var flattened = 0
        var droppedSubtaskFields = 0
        var unreadDates = 0

        for row in rows.dropFirst() {
            let type = header.value("TYPE", in: row).lowercased()
            let content = header.value("CONTENT", in: row)
            switch type {
            case "section":
                guard !content.isEmpty else { continue }
                currentList = builder.list(named: "\(projectName) / \(content)")
                parentIndex = nil
                lastTaskIndex = nil
            case "note":
                guard !content.isEmpty else { continue }
                if let index = lastTaskIndex, !lastWasSubtask {
                    builder.appendNote(content, toTask: index)
                } else {
                    builder.warn("A comment that isn't on a task was skipped.", line: row.line)
                }
            case "task":
                let (title, labels) = Self.splitLabels(content)
                guard !title.isEmpty else {
                    builder.warn("A task with no name was skipped.", line: row.line)
                    continue
                }
                let indent = Int(header.value("INDENT", in: row)) ?? 1
                let description = header.value("DESCRIPTION", in: row)
                let date = header.value("DATE", in: row)
                if indent >= 2, let parent = parentIndex {
                    if indent > 2 { flattened += 1 }
                    if !description.isEmpty || !date.isEmpty || !labels.isEmpty { droppedSubtaskFields += 1 }
                    builder.addSubtask(title, toTask: parent)
                    lastWasSubtask = true
                    continue
                }
                var task = builder.newTask(title: title, listID: currentList)
                task.priority = Self.priority(header.value("PRIORITY", in: row))
                task.notes = description
                task.tagIDs = labels.map { builder.tag(named: $0) }
                if !date.isEmpty {
                    let parsed = QuickAddParser.parse(date, context: context.parserContext)
                    if let day = parsed.dueDay {
                        task.dueDay = day.string
                        task.dueMinute = parsed.dueMinute
                        task.recurrence = parsed.recurrence?.resolved(anchor: day)
                        if !parsed.title.trimmingCharacters(in: .whitespaces).isEmpty {
                            task.notes = Self.join(task.notes, "Todoist date: \(date)")
                        }
                    } else {
                        unreadDates += 1
                        task.notes = Self.join(task.notes, "Todoist date: \(date)")
                    }
                }
                if let minutes = Int(header.value("DURATION", in: row)), minutes > 0,
                    header.value("DURATION_UNIT", in: row).lowercased() != "day"
                {
                    task.durationMinutes = minutes
                }
                let deadline = header.value("DEADLINE", in: row)
                if !deadline.isEmpty { task.notes = Self.join(task.notes, "Deadline: \(deadline)") }
                parentIndex = builder.add(task)
                lastTaskIndex = parentIndex
                lastWasSubtask = false
            default:
                continue  // "meta" rows (view style) and anything newer.
            }
        }

        if flattened > 0 {
            builder.warn("\(flattened) deeply nested sub-task(s) were moved up to one level (Dayline has one level).")
        }
        if droppedSubtaskFields > 0 {
            builder.warn(
                "\(droppedSubtaskFields) sub-task(s) had a description, date or labels; Dayline sub-tasks keep only the name."
            )
        }
        if unreadDates > 0 {
            builder.warn("\(unreadDates) date(s) couldn't be read; they're kept in the task's notes.")
        }
        builder.dropEmptyLists(keeping: [])
        return builder.plan()
    }

    static func projectName(_ fileName: String?) -> String {
        guard let fileName, !fileName.isEmpty else { return "Todoist" }
        let base = (fileName as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
        return base.isEmpty ? "Todoist" : base
    }

    /// p1 → High, p2 → Medium, p3 → Low, p4 or blank → none.
    static func priority(_ value: String) -> Int {
        switch Int(value) {
        case 1: 3
        case 2: 2
        case 3: 1
        default: 0
        }
    }

    /// "Buy milk @errands @home" → ("Buy milk", ["errands", "home"]).
    static func splitLabels(_ content: String) -> (title: String, labels: [String]) {
        var labels: [String] = []
        var words: [Substring] = []
        for word in content.split(separator: " ", omittingEmptySubsequences: false) {
            if word.count > 1, word.first == "@" {
                labels.append(String(word.dropFirst()))
            } else {
                words.append(word)
            }
        }
        let title = words.joined(separator: " ").split(separator: " ").joined(separator: " ")
        return (title, labels)
    }

    static func join(_ notes: String, _ line: String) -> String {
        notes.isEmpty ? line : notes + "\n\n" + line
    }
}

/// Shared bookkeeping for the CSV importers: one import folder, lists by name, tags by normalized name.
struct PlanBuilder {
    let source: ImportSource
    let context: ImportContext
    private(set) var folder: FolderRecord
    private var lists: [ListRecord] = []
    private var listsByKey: [String: UUID] = [:]
    private var tags: [TagRecord] = []
    private var tagsByKey: [String: UUID] = [:]
    private var tasks: [TaskRecord] = []
    private var warnings: [ImportWarning] = []

    init(source: ImportSource, context: ImportContext) {
        self.source = source
        self.context = context
        folder = FolderRecord(
            id: UUID(), name: source.importFolderName ?? source.displayName, createdAt: context.now,
            updatedAt: context.now)
    }

    /// The list with this name in the import folder, created on first use.
    mutating func list(named name: String) -> UUID {
        let key = NameNormalization.key(name)
        if let id = listsByKey[key] { return id }
        let record = ListRecord(
            id: UUID(), name: name, folderID: folder.id, sortOrder: Double(lists.count), createdAt: context.now,
            updatedAt: context.now)
        lists.append(record)
        listsByKey[key] = record.id
        return record.id
    }

    mutating func tag(named raw: String) -> UUID {
        let name = raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@#"))
        let key = NameNormalization.key(name)
        if let id = tagsByKey[key] { return id }
        let record = TagRecord(id: UUID(), name: name, sortOrder: Double(tags.count))
        tags.append(record)
        tagsByKey[key] = record.id
        return record.id
    }

    func newTask(title: String, listID: UUID?) -> TaskRecord {
        TaskRecord(
            id: UUID(), title: title, listID: listID, sortOrder: Double(tasks.count), createdAt: context.now,
            updatedAt: context.now)
    }

    @discardableResult
    mutating func add(_ task: TaskRecord) -> Int {
        var task = task
        var seen = Set<UUID>()
        task.tagIDs = task.tagIDs.filter { seen.insert($0).inserted }
        tasks.append(task)
        return tasks.count - 1
    }

    mutating func addSubtask(_ title: String, toTask index: Int, isCompleted: Bool = false) {
        let order = Double(tasks[index].subtasks.count)
        tasks[index].subtasks.append(
            SubtaskRecord(id: UUID(), title: title, isCompleted: isCompleted, sortOrder: order))
    }

    mutating func appendNote(_ note: String, toTask index: Int) {
        tasks[index].notes = TodoistImporter.join(tasks[index].notes, note)
    }

    mutating func warn(_ message: String, line: Int? = nil) {
        warnings.append(ImportWarning(message, line: line))
    }

    /// Removes lists no task uses (e.g. a project whose tasks are all in sections).
    mutating func dropEmptyLists(keeping: Set<UUID>) {
        let used = Set(tasks.compactMap(\.listID)).union(keeping)
        lists.removeAll { !used.contains($0.id) }
        for index in lists.indices { lists[index].sortOrder = Double(index) }
    }

    func plan() -> ImportPlan {
        let folders = lists.isEmpty ? [] : [folder]
        return ImportPlan(
            source: source,
            payload: DaylineExport(exportedAt: context.now, folders: folders, lists: lists, tags: tags, tasks: tasks),
            warnings: warnings)
    }
}
