import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineImport

// MARK: - Helpers

private let now = Date(timeIntervalSince1970: 1_796_126_400)  // 2026-12-01T12:00:00Z

private func context(fileName: String? = nil) -> ImportContext {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return ImportContext(now: now, calendar: calendar, fileName: fileName)
}

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
    return try Data(contentsOf: url)
}

@MainActor
private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
        for: Schema(versionedSchema: CurrentSchema.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
}

private func task(_ plan: ImportPlan, _ title: String) throws -> TaskRecord {
    try #require(plan.payload.tasks.first { $0.title == title })
}

private func listName(_ plan: ImportPlan, _ task: TaskRecord) -> String? {
    plan.payload.lists.first { $0.id == task.listID }?.name
}

private func tagNames(_ plan: ImportPlan, _ task: TaskRecord) -> [String] {
    task.tagIDs.compactMap { id in plan.payload.tags.first { $0.id == id }?.name }.sorted()
}

// MARK: - CSV

@Test func csvHandlesQuotesLineBreaksCRLFAndBOM() {
    let text = "\u{FEFF}a,\"b, c\",\"say \"\"hi\"\"\"\r\n1,\"two\nlines\",3\r\nlast,,"
    let rows = CSV.rows(text)
    #expect(rows.map(\.fields) == [["a", "b, c", "say \"hi\""], ["1", "two\nlines", "3"], ["last", "", ""]])
    #expect(rows.map(\.line) == [1, 2, 4])
}

// MARK: - Todoist

@Test func todoistFixtureBuildsListsTasksSubtasksAndTags() throws {
    let plan = try ImportDetector.plan(
        try fixture("Home Renovation.csv"), context: context(fileName: "Home Renovation.csv"))
    #expect(plan.source == .todoist)
    #expect(plan.payload.folders.map(\.name) == ["Imported from Todoist"])
    #expect(plan.payload.lists.map(\.name) == ["Home Renovation", "Home Renovation / Garden"])
    #expect(plan.payload.lists.allSatisfy { $0.folderID == plan.payload.folders[0].id })
    #expect(plan.payload.tags.map(\.name).sorted() == ["Home", "phone", "urgent"])
    #expect(plan.counts.tasks == 4)
    #expect(plan.counts.subtasks == 2)

    let plumber = try task(plan, "Call the plumber")
    #expect(plumber.priority == 3)
    #expect(plumber.dueDay == "2026-12-02")
    #expect(plumber.dueMinute == 9 * 60)
    #expect(plumber.durationMinutes == 30)
    #expect(plumber.notes == "Ask about the leak\n\nThey're free on weekdays")
    #expect(tagNames(plan, plumber) == ["phone", "urgent"])
    #expect(listName(plan, plumber) == "Home Renovation")

    let paint = try task(plan, "Buy paint")
    #expect(paint.priority == 0)
    #expect(paint.subtasks.map(\.title) == ["White for the hall", "Grey for the kitchen"])

    let water = try task(plan, "Water the plants")
    #expect(water.priority == 1)
    #expect(water.recurrence?.frequency == .daily)
    #expect(water.dueDay != nil)
    #expect(listName(plan, water) == "Home Renovation / Garden")

    let mow = try task(plan, "Mow the lawn, front and back")
    #expect(mow.priority == 2)
    #expect(mow.dueDay == nil)
    #expect(mow.notes.contains("Todoist date: someday maybe"))
    #expect(mow.notes.contains("Deadline: 2026-12-20"))

    let messages = plan.warnings.map(\.message).joined(separator: "\n")
    #expect(messages.contains("moved up to one level"))
    #expect(messages.contains("couldn't be read"))
}

@Test(arguments: [("1", 3), ("2", 2), ("3", 1), ("4", 0), ("", 0)])
func todoistPriorityRunsP1High(value: String, expected: Int) {
    #expect(TodoistImporter.priority(value) == expected)
}

@Test func todoistMissingColumnsIsAnError() {
    let data = Data("TYPE,DESCRIPTION\ntask,x\n".utf8)
    #expect(throws: ImportError.missingColumns(["CONTENT"])) {
        try TodoistImporter().plan(data, context: context())
    }
}

// MARK: - TickTick

@Test func tickTickFixtureMapsFoldersChecklistsRepeatsAndChildren() throws {
    let plan = try ImportDetector.plan(try fixture("ticktick-backup.csv"), context: context(fileName: "backup.csv"))
    #expect(plan.source == .ticktick)
    #expect(plan.payload.folders.map(\.name) == ["Imported from TickTick"])
    #expect(Set(plan.payload.lists.map(\.name)) == ["Work / Projects", "Personal / Habits"])
    #expect(plan.payload.tags.map(\.name).sorted() == ["health", "q4", "work"])
    #expect(plan.counts.tasks == 7)

    let report = try task(plan, "Ship the report")
    #expect(report.priority == 3)
    #expect(report.dueDay == "2026-12-03")
    #expect(report.dueMinute == 14 * 60)  // London is on GMT in December.
    #expect(report.reminderOffsets == [15])
    #expect(tagNames(plan, report) == ["q4", "work"])
    #expect(report.subtasks.map(\.title) == ["Draft outline"])
    #expect(report.subtasks.map(\.isCompleted) == [true])
    #expect(report.createdAt == Date(timeIntervalSince1970: 1_795_168_800))

    let pack = try task(plan, "Pack for trip")
    #expect(pack.listID == nil)
    #expect(pack.dueDay == "2026-12-05")
    #expect(pack.dueMinute == nil)
    #expect(pack.priority == 1)
    #expect(pack.subtasks.map(\.title) == ["Passport", "Charger"])
    #expect(pack.subtasks.map(\.isCompleted) == [false, true])
    #expect(pack.notes == "Remember the adapter")

    let stretch = try task(plan, "Stretch")
    #expect(stretch.recurrence == .weekly(on: [.monday, .wednesday, .friday]))
    #expect(stretch.dueMinute == 7 * 60)

    let rent = try task(plan, "Pay rent")
    #expect(rent.recurrence?.monthly == .dayOfMonth(1))
    #expect(rent.recurrence?.end == .count(12))

    let odd = try task(plan, "Odd repeat")
    #expect(odd.recurrence == nil)
    #expect(odd.notes.contains("TickTick repeat: RRULE:FREQ=HOURLY;INTERVAL=2"))

    let old = try task(plan, "Old task")
    #expect(old.isCompleted)
    #expect(old.completedAt == Date(timeIntervalSince1970: 1_791_192_600))

    let meeting = try task(plan, "Meeting block")
    #expect(meeting.dueMinute == 9 * 60)
    #expect(meeting.durationMinutes == 90)

    let messages = plan.warnings.map(\.message).joined(separator: "\n")
    #expect(messages.contains("can't be represented"))
    #expect(messages.contains("keep only the name"))
}

@Test(arguments: [("0", 0), ("1", 1), ("3", 2), ("5", 3), ("p5", 3), ("x", 0)])
func tickTickPriority(value: String, expected: Int) {
    #expect(TickTickImporter.priority(value) == expected)
}

@Test func tickTickRemindersKeepOnlyBeforeDue() {
    let result = TickTickImporter.reminderOffsets("TRIGGER:-PT15M,TRIGGER:PT0S,TRIGGER:P0DT9H0M0S,-P1D")
    #expect(result.offsets == [0, 15, 1440])
    #expect(result.dropped == 1)
}

@Test func tickTickWithoutHeaderIsAnError() {
    #expect(throws: ImportError.missingColumns(["Title", "List Name"])) {
        try TickTickImporter().plan(Data("\"Folder Name\",\"Name\"\n".utf8), context: context())
    }
}

// MARK: - RRULE

@Test(arguments: [
    ("RRULE:FREQ=DAILY;INTERVAL=2", RecurrenceRule(frequency: .daily, interval: 2)),
    ("FREQ=WEEKLY;BYDAY=TU,TH;WKST=MO", RecurrenceRule.weekly(on: [.tuesday, .thursday])),
    ("RRULE:FREQ=MONTHLY;BYMONTHDAY=-1", RecurrenceRule.monthly(.dayOfMonth(31))),
    ("RRULE:FREQ=MONTHLY;BYDAY=2MO", RecurrenceRule.monthly(.ordinalWeekday(ordinal: 2, weekday: .monday))),
    ("RRULE:FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1", RecurrenceRule.monthly(.ordinalWeekday(ordinal: -1, weekday: .friday))),
    ("RRULE:FREQ=YEARLY;BYMONTH=3;BYMONTHDAY=14", RecurrenceRule.yearly(month: 3, day: 14)),
    ("RRULE:FREQ=DAILY;TT_SKIP=HOLIDAY", RecurrenceRule.daily),
])
func rruleMaps(text: String, expected: RecurrenceRule) {
    #expect(RRuleMapper.map(text)?.rule == expected)
}

@Test(arguments: [
    "RRULE:FREQ=HOURLY", "RRULE:FREQ=MONTHLY;BYMONTHDAY=1,15", "RRULE:FREQ=YEARLY;BYMONTH=1,6",
    "RRULE:FREQ=MONTHLY;BYDAY=5MO", "RRULE:FREQ=WEEKLY;BYHOUR=9", "nonsense",
])
func rruleRejectsWhatDaylineCantRepeat(text: String) {
    #expect(RRuleMapper.map(text) == nil)
}

@Test func rruleKeepsEndsAsNotes() throws {
    let mapping = try #require(RRuleMapper.map("RRULE:FREQ=WEEKLY;UNTIL=20270131T000000Z"))
    #expect(mapping.rule.end == .until(LocalDay(year: 2027, month: 1, day: 31)!))
    #expect(mapping.notes == ["ends on 2027-01-31"])
}

// MARK: - Dayline JSON

@MainActor
private func seed(_ context: ModelContext) -> (task: TodoTask, tag: DaylineModels.Tag) {
    let folder = Folder(
        name: "Work", colorHex: "blue", sortOrder: 1, now: Date(timeIntervalSince1970: 1_700_000_000.123_4))
    folder.isCollapsed = true
    context.insert(folder)
    let list = TaskList(name: "🚀 Launch", colorHex: "#FF8800", symbolName: "flag", folder: folder, now: now)
    list.isArchived = false
    context.insert(list)
    let tag = DaylineModels.Tag(name: "deep work", colorHex: "purple", sortOrder: 2)
    context.insert(tag)
    let task = TodoTask(title: "Write the plan", list: list, sortOrder: 0.5, now: now.addingTimeInterval(0.000_7))
    task.notesMarkdown = "**Bold** notes\nwith a second line"
    task.priorityLevel = .high
    task.dueLocalDay = LocalDay(year: 2026, month: 12, day: 3)
    task.dueMinute = 9 * 60 + 30
    task.durationMinutes = 45
    task.reminderOffsets = [0, 10]
    task.recurrenceRule = .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday), every: 2)
    task.tags = [tag]
    context.insert(task)
    let subtask = Subtask(title: "Outline", sortOrder: 1)
    subtask.isCompleted = true
    context.insert(subtask)
    subtask.task = task
    let done = TodoTask(title: "Inbox item", now: Date.distantPast)
    done.isCompleted = true
    done.completedAt = now
    context.insert(done)
    context.insert(DismissedEvent(eventExternalID: "abc@example", occurrenceDay: "2026-12-01", dismissedAt: now))
    context.insert(
        Completion(taskID: task.id, title: "Write the plan", listID: list.id, completedAt: now, wasRepeating: true))
    return (task, tag)
}

@MainActor
@Test func exportWipeImportRestoresEverything() throws {
    let source = try makeContainer()
    let (seededTask, _) = seed(source.mainContext)
    try source.mainContext.save()
    let settings: [String: SettingValue] = [
        "weekStart": .int(2), "accentColorHex": .string("green"), "compactRows": .bool(true),
    ]
    let first = try DaylineExporter.document(
        from: source.mainContext, settings: settings, exportedAt: now, generator: "Tests")
    let bytes = try first.encoded()

    let restored = try makeContainer()  // "wiped"
    let plan = try ImportDetector.plan(bytes, context: context(fileName: "Dayline-Export-2026-12-01.json"))
    #expect(plan.source == .dayline)
    #expect(plan.warnings.isEmpty)
    #expect(plan.payload.settings == settings)
    let result = try ImportApplier.apply(plan, to: restored.mainContext, now: now)
    #expect(result.taskIDs.count == 2)
    #expect(result.skipped == 0)

    let second = try DaylineExporter.document(
        from: restored.mainContext, settings: settings, exportedAt: now, generator: "Tests")
    #expect(second == first)
    #expect(try second.encoded() == bytes)

    // Spot-check the model by UUID.
    let id = seededTask.id
    let copy = try #require(
        try restored.mainContext.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first)
    #expect(copy.title == seededTask.title)
    #expect(copy.recurrenceRule == seededTask.recurrenceRule)
    #expect(copy.reminderOffsets == [0, 10])
    #expect(copy.list?.folder?.name == "Work")
    #expect(copy.tags?.map(\.name) == ["deep work"])
    #expect(copy.orderedSubtasks.map(\.title) == ["Outline"])
    #expect(copy.list?.id == seededTask.list?.id)
}

@MainActor
@Test func jsonImportMergesByUUID() throws {
    let container = try makeContainer()
    let (task, _) = seed(container.mainContext)
    try container.mainContext.save()
    var document = try DaylineExporter.document(from: container.mainContext, exportedAt: now)
    document.tasks[document.tasks.firstIndex { $0.id == task.id }!].title = "Renamed elsewhere"
    let plan = try DaylineJSONImporter().plan(try document.encoded(), context: context())

    let skipped = try ImportApplier.apply(plan, to: container.mainContext, conflict: .skip, now: now)
    #expect(skipped.createdCount == 0)
    #expect(task.title == "Write the plan")

    let overwritten = try ImportApplier.apply(plan, to: container.mainContext, conflict: .overwrite, now: now)
    #expect(overwritten.createdCount == 0)
    #expect(overwritten.overwritten > 0)
    #expect(task.title == "Renamed elsewhere")
    #expect(task.orderedSubtasks.map(\.title) == ["Outline"])
    #expect(try container.mainContext.fetchCount(FetchDescriptor<Subtask>()) == 1)
}

@Test func exportDatesAreMillisecondISO8601() throws {
    #expect(ExportDate.string(Date(timeIntervalSince1970: 1.2345)) == "1970-01-01T00:00:01.235Z")
    #expect(ExportDate.string(Date(timeIntervalSince1970: -0.5)) == "1969-12-31T23:59:59.500Z")
    for date in [Date.distantPast, Date(timeIntervalSince1970: 1_700_000_000.123), now] {
        #expect(ExportDate.date(ExportDate.string(date)) == ExportDate.rounded(date))
    }
    #expect(ExportDate.date("2026-12-01T12:00:00Z") == now)
    #expect(DaylineExporter.fileName(for: now, calendar: context().calendar) == "Dayline-Export-2026-12-01.json")
}

// MARK: - Applying other apps' imports

@MainActor
@Test func foreignImportReusesTagsAndUndoesCleanly() throws {
    let container = try makeContainer()
    let store = container.mainContext
    let home = DaylineModels.Tag(name: "home", sortOrder: 0)
    store.insert(home)
    store.insert(Folder(name: "Imported from Todoist", now: now))
    try store.save()

    let plan = try TodoistImporter().plan(
        try fixture("Home Renovation.csv"), context: context(fileName: "Home Renovation.csv"))
    let result = try ImportApplier.apply(plan, to: store, now: now)
    #expect(result.folderIDs.count == 1)
    #expect(result.tagIDs.count == 2)  // phone, urgent; "Home" matched "home"
    let folders = try store.fetch(FetchDescriptor<Folder>()).map(\.name).sorted()
    #expect(folders == ["Imported from Todoist", "Imported from Todoist 2"])
    let water = try #require(try store.fetch(FetchDescriptor<TodoTask>()).first { $0.title == "Water the plants" })
    #expect(water.tags?.first?.id == home.id)

    try ImportApplier.undo(result, in: store)
    #expect(try store.fetchCount(FetchDescriptor<TodoTask>()) == 0)
    #expect(try store.fetchCount(FetchDescriptor<TaskList>()) == 0)
    #expect(try store.fetchCount(FetchDescriptor<Subtask>()) == 0)
    #expect(try store.fetch(FetchDescriptor<Folder>()).map(\.name) == ["Imported from Todoist"])
    #expect(try store.fetch(FetchDescriptor<DaylineModels.Tag>()).map(\.name) == ["home"])
}

// MARK: - Malformed files

@Test func malformedFilesExplainThemselves() throws {
    #expect(throws: ImportError.empty) { try ImportDetector.plan(Data(), context: context()) }
    #expect(throws: ImportError.unrecognizedFormat) {
        try ImportDetector.plan(Data("just some notes".utf8), context: context(fileName: "notes.txt"))
    }
    #expect(throws: ImportError.notDaylineExport) {
        try ImportDetector.plan(Data(#"{"hello": 1}"#.utf8), context: context(fileName: "x.json"))
    }
    #expect(throws: ImportError.unsupportedVersion(2)) {
        try ImportDetector.plan(
            Data(#"{"format": "dayline-export", "version": 2, "exportedAt": "2026-12-01T12:00:00.000Z"}"#.utf8),
            context: context())
    }
    let damaged = #"""
        {"format": "dayline-export", "version": 1, "exportedAt": "2026-12-01T12:00:00.000Z",
         "tasks": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "createdAt": "2026-12-01T12:00:00.000Z"}]}
        """#
    do {
        _ = try ImportDetector.plan(Data(damaged.utf8), context: context())
        Issue.record("Expected an error")
    } catch let ImportError.malformedJSON(detail) {
        #expect(detail.contains("title"))
        #expect(detail.contains("tasks"))
    }
    #expect(throws: ImportError.malformedJSON("The given data was not valid JSON.")) {
        try ImportDetector.plan(Data("{ nope".utf8), context: context())
    }
    #expect(ImportError.unsupportedVersion(2).errorDescription?.contains("Update Dayline") == true)
}

@MainActor
@Test func importValidatesTaskFields() throws {
    let json = #"""
        {"format": "dayline-export", "version": 1, "exportedAt": "2026-12-01T12:00:00.000Z",
         "tasks": [
          {"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "title": "Bad", "createdAt": "2026-12-01T12:00:00.000Z",
           "dueDay": "garbage", "dueMinute": 5000, "reminderOffsets": [-5, 10, 10]},
          {"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "title": "Twice", "createdAt": "2026-12-01T12:00:00.000Z",
           "dueDay": "2026-12-03", "dueMinute": 5000, "durationMinutes": -3, "reminderOffsets": [-5, 10, 10]}
         ]}
        """#
    let plan = try DaylineJSONImporter().plan(Data(json.utf8), context: context())
    let bad = plan.payload.tasks[0]
    #expect(bad.dueDay == nil)
    #expect(bad.dueMinute == nil)
    let twice = plan.payload.tasks[1]
    #expect(twice.dueDay == "2026-12-03")
    #expect(twice.dueMinute == nil)
    #expect(twice.durationMinutes == nil)
    #expect(twice.reminderOffsets == [10])
    let container = try makeContainer()  // keep the container alive while using its context
    let store = container.mainContext
    let result = try ImportApplier.apply(plan, to: store, now: now)
    #expect(result.taskIDs.count == 1)
    #expect(try store.fetchCount(FetchDescriptor<TodoTask>()) == 1)
}

/// D42: a checklist exports its kind and imports as a checklist; ordinary lists leave `kind` out.
@MainActor
@Test func exportCarriesListKind() throws {
    let source = try makeContainer()
    let groceries = TaskList(name: "Groceries", now: now)
    groceries.listKind = .checklist
    source.mainContext.insert(groceries)
    source.mainContext.insert(TaskList(name: "Work", now: now))
    try source.mainContext.save()
    let document = try DaylineExporter.document(from: source.mainContext, exportedAt: now)
    #expect(document.lists.first { $0.name == "Groceries" }?.kind == "checklist")
    #expect(document.lists.first { $0.name == "Work" }?.kind == nil)

    let restored = try makeContainer()
    let plan = try ImportDetector.plan(try document.encoded(), context: context(fileName: "export.json"))
    _ = try ImportApplier.apply(plan, to: restored.mainContext, now: now)
    let lists = try restored.mainContext.fetch(FetchDescriptor<TaskList>())
    #expect(lists.first { $0.name == "Groceries" }?.isChecklist == true)
    #expect(lists.first { $0.name == "Work" }?.listKind == .tasks)
}
