import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct TaskEditingTests {
    let today = LocalDay("2026-12-01")!

    @Test func scheduleClearsTimeWithTheDay() throws {
        let f = try Fixture()
        let task = try f.tasks.create(
            title: "x", dueDay: today, dueTime: TimeOfDay(hour: 9), durationMinutes: 30)
        f.clock.advance()
        try f.tasks.schedule([task], on: today.adding(days: 1))
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 540, "moving the day keeps the time")
        try f.tasks.schedule([task], on: nil)
        #expect(task.dueDay == nil)
        #expect(task.dueMinute == nil)
        #expect(task.durationMinutes == nil)
        #expect(task.updatedAt == f.clock.now)
    }

    @Test func bulkPriorityMoveAndComplete() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Home")
        let a = try f.tasks.create(title: "a")
        let b = try f.tasks.create(title: "b")
        try f.tasks.setPriority([a, b], to: .high)
        try f.tasks.move([a, b], to: list)
        #expect([a, b].allSatisfy { $0.priorityLevel == .high && $0.list === list })
        #expect(a.sortOrder < b.sortOrder)
        try f.tasks.complete([a, b])
        #expect(a.isCompleted && b.isCompleted)
        try f.tasks.toggleCompletion(a)
        #expect(!a.isCompleted)
        try f.tasks.delete([a, b])
        #expect(try f.count(TodoTask.self) == 0)
    }

    @Test func toggleTagAddsToAllThenRemovesFromAll() throws {
        let f = try Fixture()
        let tag = try f.organization.tag(named: "work")
        let a = try f.tasks.create(title: "a", tags: [tag])
        let b = try f.tasks.create(title: "b")
        try f.tasks.toggleTag(tag, on: [a, b])
        #expect(a.hasTag(tag) && b.hasTag(tag))
        #expect(a.tags?.count == 1, "no duplicate tag on a task that already had it")
        try f.tasks.toggleTag(tag, on: [a, b])
        #expect(!a.hasTag(tag) && !b.hasTag(tag))
        #expect(try f.count(DaylineModels.Tag.self) == 1)
    }

    @Test func setTagAddsOrRemovesRegardlessOfCurrentState() throws {
        let f = try Fixture()
        let tag = try f.organization.tag(named: "work")
        let a = try f.tasks.create(title: "a", tags: [tag])
        let b = try f.tasks.create(title: "b")
        let stampA = a.updatedAt
        f.clock.advance()
        try f.tasks.setTag(tag, on: [a, b], present: true)
        #expect(a.hasTag(tag) && b.hasTag(tag))
        #expect(a.tags?.count == 1, "no duplicate tag on a task that already had it")
        #expect(a.updatedAt == stampA, "a task already tagged isn't touched")
        #expect(b.updatedAt == f.clock.now)
        // Adding again is a no-op, not a toggle.
        try f.tasks.setTag(tag, on: [a, b], present: true)
        #expect(a.hasTag(tag) && b.hasTag(tag))
        try f.tasks.setTag(tag, on: [a], present: false)
        #expect(!a.hasTag(tag) && b.hasTag(tag))
        try f.tasks.setTag(tag, on: [a], present: false)
        #expect(!a.hasTag(tag))
        #expect(try f.count(DaylineModels.Tag.self) == 1)
    }

    @Test func duplicateCopiesEverythingAndLandsRightAfter() throws {
        let f = try Fixture()
        let tag = try f.organization.tag(named: "x")
        let first = try f.tasks.create(
            title: "Original", dueDay: today, dueTime: TimeOfDay(hour: 8), durationMinutes: 20, priority: .medium,
            tags: [tag], notesMarkdown: "**notes**", recurrence: .daily)
        first.reminderOffsets = [10]
        let sub = try f.tasks.addSubtask("one", to: first)
        try f.tasks.setSubtask(sub, completed: true)
        try f.tasks.addSubtask("two", to: first)
        try f.tasks.create(title: "Next")

        let copy = try f.tasks.duplicate(first)
        #expect(copy.id != first.id)
        #expect(copy.title == "Original")
        #expect(copy.notesMarkdown == "**notes**")
        #expect(copy.priorityLevel == .medium)
        #expect(copy.dueDay == first.dueDay && copy.dueMinute == 480 && copy.durationMinutes == 20)
        #expect(copy.reminderOffsets == [10])
        #expect(copy.recurrenceRule == .daily)
        #expect(copy.hasTag(tag))
        #expect(copy.orderedSubtasks.map(\.title) == ["one", "two"])
        #expect(copy.orderedSubtasks.map(\.isCompleted) == [true, false])
        #expect(try f.titles(TaskQueries.inbox()) == ["Original", "Original", "Next"])
        #expect(try f.count(Subtask.self) == 4)
    }

    @Test func subtaskInsertsAfterAndCompleteAll() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x")
        let one = try f.tasks.addSubtask("1", to: task)
        try f.tasks.addSubtask("3", to: task)
        try f.tasks.addSubtask("2", to: task, after: one)
        #expect(task.orderedSubtasks.map(\.title) == ["1", "2", "3"])

        try f.tasks.completeAllSubtasks(of: task)
        let allDone = task.orderedSubtasks.allSatisfy { $0.isCompleted }
        #expect(allDone)
        #expect(!task.isCompleted, "auto-complete is off by default")
    }

    @Test func insertAfterSurvivesAnExhaustedGap() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x")
        let first = try f.tasks.addSubtask("first", to: task)
        try f.tasks.addSubtask("last", to: task)
        var previous = first
        for index in 0..<70 { previous = try f.tasks.addSubtask("n\(index)", to: task, after: previous) }
        let titles = task.orderedSubtasks.map(\.title)
        #expect(titles.first == "first")
        #expect(titles.last == "last")
        #expect(titles[1] == "n0")
        #expect(titles[70] == "n69")
    }

    @Test func autoCompleteParentWhenTheSettingIsOn() throws {
        var settings = DaylineSettings()
        settings.autoCompleteParentWhenSubtasksDone = true
        let f = try Fixture(settings: settings)
        let task = try f.tasks.create(title: "x")
        let a = try f.tasks.addSubtask("a", to: task)
        let b = try f.tasks.addSubtask("b", to: task)
        try f.tasks.setSubtask(a, completed: true)
        #expect(!task.isCompleted)
        try f.tasks.setSubtask(b, completed: true)
        #expect(task.isCompleted)
    }

    @Test func autoCompleteAdvancesARepeatingParent() throws {
        var settings = DaylineSettings()
        settings.autoCompleteParentWhenSubtasksDone = true
        let f = try Fixture(clock: TestClock(instant("2026-12-01T10:00:00-05:00")), settings: settings)
        let task = try f.tasks.create(title: "x", dueDay: today, recurrence: .daily)
        let a = try f.tasks.addSubtask("a", to: task)
        try f.tasks.setSubtask(a, completed: true)
        #expect(!task.isCompleted)
        #expect(task.dueDay == "2026-12-02")
        #expect(!a.isCompleted, "subtasks reset on repeat")
    }

    @Test func showCompletedQueries() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Home")
        let tag = try f.organization.tag(named: "t")
        let open = try f.tasks.create(title: "open", list: list, tags: [tag])
        let done = try f.tasks.create(title: "done", list: list, tags: [tag])
        try f.tasks.complete(done)
        try f.tasks.create(title: "inbox open")
        let inboxDone = try f.tasks.create(title: "inbox done")
        try f.tasks.complete(inboxDone)

        func titles(_ selection: SidebarSelection) throws -> Set<String> {
            Set(
                try f.context.fetch(TaskQueries.descriptor(for: selection, today: today, includeCompleted: true))
                    .map(\.title))
        }
        #expect(try titles(.list(list.id)) == ["open", "done"])
        #expect(try titles(.tag(tag.id)) == ["open", "done"])
        #expect(try titles(.smart(.inbox)) == ["inbox open", "inbox done"])
        #expect(try titles(.smart(.all)).count == 4)
        let parts = TaskGrouping.partitionCompleted([done, open])
        #expect(parts.open.map(\.title) == ["open"])
        #expect(parts.completed.map(\.title) == ["done"])
    }

    @Test func everyFieldSurvivesReopeningTheStore() throws {
        let directory = URL.temporaryDirectory.appending(path: "dayline-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "store.sqlite")
        func open() throws -> ModelContainer {
            try ModelContainer(
                for: ModelContainerFactory.schema, migrationPlan: DaylineMigrationPlan.self,
                configurations: ModelConfiguration(schema: ModelContainerFactory.schema, url: url))
        }

        var taskID: UUID?
        do {
            let container = try open()
            let context = container.mainContext
            let clock = TestClock()
            let organization = OrganizationRepository(context: context, now: { clock.now })
            let tasks = TaskRepository(
                context: context, now: { clock.now },
                recurrence: ScheduleRecurrenceAdvancer(calendar: calendar("America/New_York")))
            let folder = try organization.createFolder(name: "🏠 Home", colorHex: "#FF9500")
            let list = try organization.createList(
                name: "Chores", folder: folder, colorHex: "#34C759", symbolName: "house")
            let tag = try organization.tag(named: "🎉")
            let task = try tasks.create(
                title: "Everything", list: list, dueDay: today, dueTime: TimeOfDay(hour: 7, minute: 15),
                durationMinutes: 45, priority: .high, tags: [tag], notesMarkdown: "# Hi\n- [ ] a",
                recurrence: .weekly(on: [.monday, .thursday], every: 2))
            task.reminderOffsets = [0, 30]
            let sub = try tasks.addSubtask("sub", to: task)
            try tasks.setSubtask(sub, completed: true)
            taskID = task.id
        }

        let reopened = try open()
        let id = try #require(taskID)
        let task = try #require(
            try reopened.mainContext.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first)
        #expect(task.title == "Everything")
        #expect(task.list?.name == "Chores")
        #expect(task.list?.symbolName == "house")
        #expect(task.list?.folder?.name == "🏠 Home")
        #expect(task.dueDay == "2026-12-01")
        #expect(task.dueMinute == 435)
        #expect(task.durationMinutes == 45)
        #expect(task.priorityLevel == .high)
        #expect(task.orderedTags.map(\.name) == ["🎉"])
        #expect(task.notesMarkdown == "# Hi\n- [ ] a")
        #expect(task.recurrenceRule == .weekly(on: [.monday, .thursday], every: 2))
        #expect(task.reminderOffsets == [0, 30])
        #expect(task.orderedSubtasks.map(\.title) == ["sub"])
        #expect(task.orderedSubtasks.first?.isCompleted == true)
    }
}

struct TaskPresentationTests {
    let today = LocalDay("2026-12-01")!  // a Tuesday

    @Test(arguments: [
        (QuickSchedule.today, 1, "2026-12-01"), (.tomorrow, 1, "2026-12-02"), (.nextWeek, 1, "2026-12-06"),
        (.nextWeek, 2, "2026-12-07"), (.thisWeekend, 1, "2026-12-05"), (.thisWeekend, 2, "2026-12-05"),
    ])
    func quickSchedule(_ choice: QuickSchedule, _ firstWeekday: Int, _ expected: String) {
        #expect(choice.day(today: today, firstWeekday: firstWeekday)?.string == expected)
    }

    @Test(arguments: [("2026-12-05", "2026-12-05"), ("2026-12-06", "2026-12-06"), ("2026-12-07", "2026-12-12")])
    func thisWeekendIsTodayDuringTheWeekend(_ today: String, _ expected: String) {
        #expect(QuickSchedule.thisWeekend.day(today: LocalDay(today)!, firstWeekday: 2)?.string == expected)
    }

    @Test func menuChoicesLeaveTheWeekendToThePicker() {
        #expect(QuickSchedule.menuChoices == [.today, .tomorrow, .nextWeek, .noDate])
    }

    @Test(
        arguments: [
            ("2026-12-01", QuickSchedule.today), ("2026-12-02", .tomorrow), ("2026-12-07", .nextWeek), (nil, .noDate),
            ("2026-12-03", nil),  // Thursday: no chip
            ("2026-11-30", nil),  // overdue: no chip, not "Today"
        ] as [(String?, QuickSchedule?)])
    func matchingChip(_ due: String?, _ expected: QuickSchedule?) {
        #expect(QuickSchedule.matching(due.flatMap(LocalDay.init), today: today, firstWeekday: 2) == expected)
    }

    @Test func noDateIsNil() {
        #expect(QuickSchedule.noDate.day(today: today, firstWeekday: 1) == nil)
    }

    @Test(arguments: [
        ("", nil), ("# Title", MarkdownBlock.heading(level: 1, text: "Title")),
        ("### Three", .heading(level: 3, text: "Three")), ("#hashtag", .paragraph("#hashtag")),
        ("---", .rule), ("* * *", .rule),
        ("- item", .listItem(MarkdownListItem(depth: 0, marker: .bullet, isChecked: nil, text: "item"))),
        ("  * nested", .listItem(MarkdownListItem(depth: 1, marker: .bullet, isChecked: nil, text: "nested"))),
        ("3. third", .listItem(MarkdownListItem(depth: 0, marker: .number(3), isChecked: nil, text: "third"))),
        ("- [ ] todo", .listItem(MarkdownListItem(depth: 0, marker: .bullet, isChecked: false, text: "todo"))),
        ("- [X] done", .listItem(MarkdownListItem(depth: 0, marker: .bullet, isChecked: true, text: "done"))),
        ("> quoted", .quote("quoted")), ("plain **bold**", .paragraph("plain **bold**")),
        ("-not a list", .paragraph("-not a list")),
        (
            "2026. a year",
            .listItem(
                MarkdownListItem(depth: 0, marker: .number(2026), isChecked: nil, text: "a year"))
        ),
    ])
    func singleBlocks(_ source: String, _ expected: MarkdownBlock?) {
        #expect(MarkdownReader.blocks(from: source) == (expected.map { [$0] } ?? []))
    }

    @Test func multiBlockDocument() {
        let source = """
            # Plan

            First line
            second line

            - [x] book venue
              - deposit paid
            1. invite
            > note to self
            > continues
            ```swift
            let x = 1

            print(x)
            ```
            ***
            Tail with [link](https://example.com)
            """
        #expect(
            MarkdownReader.blocks(from: source) == [
                .heading(level: 1, text: "Plan"),
                .paragraph("First line\nsecond line"),
                .listItem(MarkdownListItem(depth: 0, marker: .bullet, isChecked: true, text: "book venue")),
                .listItem(MarkdownListItem(depth: 1, marker: .bullet, isChecked: nil, text: "deposit paid")),
                .listItem(MarkdownListItem(depth: 0, marker: .number(1), isChecked: nil, text: "invite")),
                .quote("note to self\ncontinues"),
                .code(language: "swift", text: "let x = 1\n\nprint(x)"),
                .rule,
                .paragraph("Tail with [link](https://example.com)"),
            ])
    }

    @Test func unclosedFenceStillRendersAsCode() {
        #expect(MarkdownReader.blocks(from: "```\ncode") == [.code(language: nil, text: "code")])
    }
}

@MainActor
struct RowMetadataAndTagTests {
    let today = LocalDay("2026-12-01")!

    @Test func metadataReflectsTheTask() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "🏠 Home", colorHex: "#FF9500")
        let tag = try f.organization.tag(named: "work")
        let task = try f.tasks.create(
            title: "x", list: home, dueDay: today.adding(days: -1), tags: [tag], notesMarkdown: "  note ",
            recurrence: .daily)
        let one = try f.tasks.addSubtask("1", to: task)
        try f.tasks.addSubtask("2", to: task)
        try f.tasks.setSubtask(one, completed: true)

        let elsewhere = TaskRowMetadata(task: task, today: today, contextListID: nil)
        #expect(elsewhere.dueState == .overdue)
        #expect(elsewhere.isRepeating)
        #expect(elsewhere.listName == "Home")
        #expect(elsewhere.listColorHex == "#FF9500")
        #expect(elsewhere.tagNames == ["work"])
        #expect(elsewhere.subtasks?.text == "1/2")
        #expect(elsewhere.hasNotes)

        let inside = TaskRowMetadata(task: task, today: today, contextListID: home.id)
        #expect(inside.listName == nil)

        try f.tasks.schedule([task], on: today)
        #expect(TaskRowMetadata(task: task, today: today, contextListID: nil).dueState == .today)
        try f.tasks.schedule([task], on: today.adding(days: 3))
        #expect(TaskRowMetadata(task: task, today: today, contextListID: nil).dueState == .later)

        let bare = try f.tasks.create(title: "bare")
        #expect(TaskRowMetadata(task: bare, today: today, contextListID: nil).isEmpty)
    }

    @Test func rowUnderItsDayHeaderShowsOnlyTheTime() throws {
        let f = try Fixture()
        let allDay = try f.tasks.create(title: "all day", dueDay: today)
        let timed = try f.tasks.create(title: "timed", dueDay: today, dueTime: TimeOfDay(hour: 9))

        let underHeader = TaskRowMetadata(task: allDay, today: today, contextListID: nil, contextDay: today)
        #expect(underHeader.hidesDueDay)
        #expect(!underHeader.showsDue)
        #expect(underHeader.isEmpty)

        let timedUnderHeader = TaskRowMetadata(task: timed, today: today, contextListID: nil, contextDay: today)
        #expect(timedUnderHeader.hidesDueDay)
        #expect(timedUnderHeader.showsDue)

        // A different header day (or none) keeps the date.
        let elsewhere = TaskRowMetadata(
            task: allDay, today: today, contextListID: nil, contextDay: today.adding(days: 1))
        #expect(!elsewhere.hidesDueDay)
        #expect(TaskRowMetadata(task: allDay, today: today, contextListID: nil).showsDue)
    }

    @Test func completedTasksAreNeverOverdue() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: today.adding(days: -5))
        try f.tasks.complete(task)
        #expect(TaskRowMetadata(task: task, today: today, contextListID: nil).dueState == .later)
    }

    @Test func tagSuggestions() throws {
        let f = try Fixture()
        let work = try f.organization.tag(named: "work")
        let homework = try f.organization.tag(named: "homework")
        let cafe = try f.organization.tag(named: "café")
        try f.organization.tag(named: "🎉")
        let all = try f.context.fetch(FetchDescriptor<DaylineModels.Tag>())

        #expect(TagSuggestions.suggestions(for: "wo", in: all, excluding: []).map(\.name) == ["work", "homework"])
        #expect(TagSuggestions.suggestions(for: "@WORK", in: all, excluding: [work.id]).map(\.name) == ["homework"])
        #expect(TagSuggestions.suggestions(for: "cafe", in: all, excluding: []).map(\.id) == [cafe.id])
        #expect(TagSuggestions.suggestions(for: "", in: all, excluding: [homework.id]).count == 3)
        #expect(TagSuggestions.suggestions(for: "", in: all, excluding: [], limit: 2).count == 2)

        #expect(TagSuggestions.creatableName(for: "@Work", in: all) == nil)
        #expect(TagSuggestions.creatableName(for: " @urgent ", in: all) == "urgent")
        #expect(TagSuggestions.creatableName(for: "@", in: all) == nil)
        #expect(TagSuggestions.creatableName(for: "🚀", in: all) == "🚀")
    }
}
