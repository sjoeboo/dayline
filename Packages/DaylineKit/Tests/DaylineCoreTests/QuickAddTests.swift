import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// Quick add end to end (PROJECT.md §5.4, D26): text → parse → plan → task. Today is Tuesday 1 December 2026, 10:00
/// in New York.
@MainActor
struct QuickAddTests {
    let today = LocalDay("2026-12-01")!

    var parserContext: ParserContext {
        ParserContext(
            now: instant("2026-12-01T10:00:00-05:00"), calendar: calendar("America/New_York"), weekStart: .sunday)
    }

    func add(
        _ text: String, in f: Fixture, placement: NewTaskPlacement = NewTaskPlacement(),
        ignoring: Set<QuickAddContextDefault> = [], picks: QuickAddPicks = QuickAddPicks()
    ) throws -> TodoTask {
        let catalog = QuickAddCatalog.from(
            lists: try f.context.fetch(FetchDescriptor<TaskList>()),
            tags: try f.context.fetch(FetchDescriptor<DaylineModels.Tag>()))
        let parsed = QuickAddDraft(text: text).parse(context: parserContext)
        let plan = QuickAddPlan(
            parsed: parsed, placement: placement, catalog: catalog, ignoring: ignoring, picks: picks)
        return try plan.add(tasks: f.tasks, organization: f.organization).task
    }

    // MARK: Every example in §5.4

    @Test func makeCoffee() throws {
        let f = try Fixture()
        let task = try add("make coffee 6am tomorrow", in: f)
        #expect(task.title == "make coffee")
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 6 * 60)
        #expect(task.list == nil)
    }

    @Test func payRent() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let task = try add("pay rent every month on the 1st #Home !3", in: f)
        #expect(task.title == "pay rent")
        #expect(task.recurrenceRule == .monthly(.dayOfMonth(1)))
        #expect(task.dueDay == "2026-12-01")
        #expect(task.list?.id == home.id)
        #expect(task.priorityLevel == .high)
    }

    @Test func standup() throws {
        let f = try Fixture()
        let task = try add("standup every weekday 9:30 for 15m @work", in: f)
        #expect(task.title == "standup")
        #expect(task.recurrenceRule == .everyWeekday)
        #expect(task.dueMinute == 9 * 60 + 30)
        #expect(task.durationMinutes == 15)
        #expect(task.orderedTags.map(\.name) == ["work"], "unknown tags are created")
    }

    @Test func gym() throws {
        let f = try Fixture()
        let task = try add("gym every mon, wed, fri 7pm", in: f)
        #expect(task.recurrenceRule == .weekly(on: [.monday, .wednesday, .friday]))
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 19 * 60)
    }

    @Test func waterPlants() throws {
        let f = try Fixture()
        let task = try add("water plants every other week", in: f)
        #expect(task.title == "water plants")
        #expect(task.recurrenceRule == .weekly(on: [.tuesday], every: 2))
        #expect(task.dueDay == "2026-12-01")
    }

    @Test func callMom() throws {
        let f = try Fixture()
        let task = try add("call mom next sunday", in: f)
        #expect(task.dueDay == "2026-12-06")
        #expect(task.dueMinute == nil)
    }

    @Test func renewPassport() throws {
        let f = try Fixture()
        let task = try add("renew passport in 3 weeks", in: f)
        #expect(task.title == "renew passport")
        #expect(task.dueDay == "2026-12-22")
    }

    @Test func birthday() throws {
        let f = try Fixture()
        let task = try add("birthday dec 12 every year @🎉", in: f)
        #expect(task.title == "birthday")
        #expect(task.recurrenceRule == .yearly(month: 12, day: 12))
        #expect(task.dueDay == "2026-12-12")
        #expect(task.orderedTags.map(\.name) == ["🎉"])
    }

    @Test func emojiIsNotAToken() throws {
        let f = try Fixture()
        let task = try add("review 🍕 menu", in: f)
        #expect(task.title == "review 🍕 menu")
        #expect(task.dueDay == nil)
        #expect((task.tags ?? []).isEmpty)
    }

    @Test func promptExample() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "🏠 Home")
        let coffee = try f.organization.tag(named: "☕")
        let task = try add("make coffee 6am tomorrow #Home @☕ !2", in: f)
        #expect(task.title == "make coffee")
        #expect(task.list?.id == home.id, "#Home finds a list named with a leading emoji")
        #expect(task.orderedTags.map(\.id) == [coffee.id])
        #expect(task.priorityLevel == .medium)
    }

    // MARK: Context defaults

    @Test func contextDefaultsApplyAndParsedValuesWin() throws {
        let f = try Fixture()
        let errands = try f.organization.createList(name: "Errands")
        let home = try f.organization.createList(name: "Home")
        let work = try f.organization.tag(named: "work")

        let inList = try add("milk", in: f, placement: NewTaskPlacement(listID: errands.id))
        #expect(inList.list?.id == errands.id)
        let overridden = try add("vacuum #home", in: f, placement: NewTaskPlacement(listID: errands.id))
        #expect(overridden.list?.id == home.id)

        let inToday = try add("stretch", in: f, placement: NewTaskPlacement(dueDay: today))
        #expect(inToday.dueDay == today.string)
        let later = try add("stretch friday", in: f, placement: NewTaskPlacement(dueDay: today))
        #expect(later.dueDay == "2026-12-04")

        let tagged = try add("report @urgent", in: f, placement: NewTaskPlacement(tagID: work.id))
        #expect(tagged.orderedTags.map(\.name).sorted() == ["urgent", "work"])
        let sameTag = try add("report @WORK", in: f, placement: NewTaskPlacement(tagID: work.id))
        #expect(sameTag.orderedTags.map(\.id) == [work.id], "the context tag isn't added twice")
    }

    @Test func removedContextDefaultsAreSkipped() throws {
        let f = try Fixture()
        let errands = try f.organization.createList(name: "Errands")
        let task = try add(
            "milk", in: f, placement: NewTaskPlacement(listID: errands.id, dueDay: today), ignoring: [.list, .day])
        #expect(task.list == nil)
        #expect(task.dueDay == nil)
    }

    @Test func unknownListIsCreated() throws {
        let f = try Fixture()
        let catalog = QuickAddCatalog.empty
        let parsed = QuickAddDraft(text: #"plan trip #"Side Projects""#).parse(context: parserContext)
        let plan = QuickAddPlan(parsed: parsed, placement: NewTaskPlacement(), catalog: catalog)
        #expect(plan.list == .create("Side Projects"))
        let result = try plan.add(tasks: f.tasks, organization: f.organization)
        #expect(result.createdList?.name == "Side Projects")
        #expect(result.task.list?.id == result.createdList?.id)
    }

    @Test func emptyTitleCannotBeAdded() {
        let parsed = QuickAddDraft(text: "tomorrow 6am").parse(context: parserContext)
        #expect(!QuickAddPlan(parsed: parsed, placement: NewTaskPlacement(), catalog: .empty).canAdd)
    }

    // MARK: Un-applying tokens

    @Test func disabledTokenStaysInTheTitle() throws {
        var draft = QuickAddDraft(text: "call mom tomorrow")
        let token = try #require(draft.parse(context: parserContext).tokens.first)
        draft.disable(token)
        let parsed = draft.parse(context: parserContext)
        #expect(parsed.title == "call mom tomorrow")
        #expect(parsed.dueDay == nil)
    }

    @Test func disabledTokenFollowsEditsBeforeIt() throws {
        var draft = QuickAddDraft(text: "call mom tomorrow")
        draft.disable(try #require(draft.parse(context: parserContext).tokens.first))
        draft.setText("please call mom tomorrow")
        #expect(draft.parse(context: parserContext).dueDay == nil, "still disabled after typing in front")
        draft.setText("please call mom tomorrow !2")
        let parsed = draft.parse(context: parserContext)
        #expect(parsed.dueDay == nil)
        #expect(parsed.priority == .medium)
    }

    @Test func editingADisabledTokenReappliesIt() throws {
        var draft = QuickAddDraft(text: "call mom tomorrow")
        draft.disable(try #require(draft.parse(context: parserContext).tokens.first))
        draft.setText("call mom today")
        #expect(draft.parse(context: parserContext).dueDay == today)
        draft.clear()
        #expect(draft.disabledIDs.isEmpty)
    }

    // MARK: Autocomplete

    @Test(arguments: [
        ("buy milk #", QuickAddCatalog.Kind.list, ""), ("buy milk #ho", .list, "ho"), ("x @wo", .tag, "wo"),
        (#"x #"Side Pro"#, .list, "Side Pro"), ("@", .tag, ""),
    ])
    func activeToken(_ text: String, _ kind: QuickAddCatalog.Kind, _ query: String) throws {
        let active = try #require(QuickAddCompletion.active(in: text))
        #expect(active.kind == kind)
        #expect(active.query == query)
        #expect(active.utf16Range.upperBound == text.utf16.count)
    }

    @Test(arguments: ["buy milk", "buy milk #home ", "email a@b", "x #\"Done\" "])
    func noActiveToken(_ text: String) {
        if text == "email a@b" {
            #expect(QuickAddCompletion.active(in: text) == nil, "an @ inside a word isn't a tag")
        } else {
            #expect(QuickAddCompletion.active(in: text) == nil)
        }
    }

    @Test func completionReplacesTheToken() throws {
        let list = try #require(QuickAddCompletion.active(in: "plan #si"))
        #expect(QuickAddCompletion.complete("plan #si", list, with: "Side Projects") == #"plan #"Side Projects" "#)
        let tag = try #require(QuickAddCompletion.active(in: "plan @wo"))
        #expect(QuickAddCompletion.complete("plan @wo", tag, with: "work") == "plan @work ")
    }

    @Test func fuzzySuggestions() {
        let catalog = QuickAddCatalog(
            lists: ["Home", "🏠 House", "Homework", "Side Projects", "Shopping"].map {
                QuickAddCatalog.Entry(id: UUID(), name: $0)
            },
            tags: [])
        #expect(catalog.suggestions(.list, matching: "ho").map(\.name) == ["Home", "🏠 House", "Homework", "Shopping"])
        #expect(catalog.suggestions(.list, matching: "home").map(\.name) == ["Home", "Homework"])
        #expect(catalog.suggestions(.list, matching: "proj").map(\.name) == ["Side Projects"])
        #expect(catalog.suggestions(.list, matching: "sp").map(\.name) == ["Shopping", "Side Projects"])
        #expect(catalog.suggestions(.list, matching: "zz").isEmpty)
        #expect(catalog.suggestions(.list, matching: "", limit: 2).map(\.name) == ["Home", "🏠 House"])
        #expect(catalog.list(named: "HOUSE")?.name == "🏠 House")
    }

    @Test func catalogLookupIsFastWithManyTasks() throws {
        let f = try Fixture()
        for index in 0..<50 { try f.organization.createList(name: "List \(index)") }
        let catalog = QuickAddCatalog.from(lists: try f.context.fetch(FetchDescriptor<TaskList>()), tags: [])
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<1000 {
                let parsed = QuickAddDraft(text: "make coffee 6am tomorrow #list 42 @☕ !2").parse(
                    context: parserContext)
                _ = QuickAddPlan(parsed: parsed, placement: NewTaskPlacement(), catalog: catalog)
            }
        }
        // A keystroke's parse + resolve must be far under a frame; this is 1000 of them.
        #expect(elapsed < .seconds(2))
    }
}

/// Prompt 09 acceptance: "🏠 Home" inside "📁 Personal" resolves from `#Home` and `#🏠 Home`.
@MainActor
struct OrganizationResolutionTests {
    @Test func homeResolvesWithAndWithoutItsEmoji() throws {
        let f = try Fixture()
        let personal = try f.organization.createFolder(name: "📁 Personal")
        let home = try f.organization.createList(name: "🏠 Home", folder: personal, colorHex: DaylinePalette.green.key)
        let catalog = QuickAddCatalog.from(lists: try f.context.fetch(FetchDescriptor<TaskList>()), tags: [])
        let context = ParserContext(
            now: instant("2026-12-01T10:00:00-05:00"), calendar: calendar("America/New_York"),
            knownListNames: catalog.lists.map(\.name))
        for text in ["fix door #Home", "fix door #🏠 Home", "fix door #home", "fix door #\"🏠 Home\""] {
            let parsed = QuickAddParser.parse(text, context: context)
            let plan = QuickAddPlan(parsed: parsed, placement: NewTaskPlacement(), catalog: catalog)
            #expect(
                plan.list == .existing(QuickAddCatalog.Entry(id: home.id, name: "🏠 Home", colorHex: "green")), "\(text)"
            )
            #expect(plan.title == "fix door", "\(text)")
        }
        #expect(catalog.suggestions(.list, matching: "ho").first?.name == "🏠 Home")
        #expect(home.folder?.id == personal.id)
    }

    @Test func archiveAndDuplicate() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "Trips", colorHex: "teal", symbolName: "airplane")
        let next = try f.organization.createList(name: "Zed")
        try f.tasks.create(title: "pack", list: list)
        let done = try f.tasks.create(title: "book", list: list)
        try f.tasks.complete(done)

        let copy = try f.organization.duplicate(list, tasks: f.tasks)
        #expect(copy.name == "Trips copy")
        #expect(copy.colorHex == "teal")
        #expect(copy.symbolName == "airplane")
        #expect((copy.tasks ?? []).map(\.title) == ["pack"], "open tasks only")
        #expect(copy.sortOrder > list.sortOrder && copy.sortOrder < next.sortOrder)
        #expect((list.tasks ?? []).count == 2, "the original keeps its tasks")

        try f.organization.setArchived(list, true)
        let catalog = QuickAddCatalog.from(lists: try f.context.fetch(FetchDescriptor<TaskList>()), tags: [])
        #expect(catalog.list(named: "Trips") == nil, "archived lists aren't offered")
        try f.organization.setArchived(list, false)
        #expect(!list.isArchived)
    }

    @Test func namesAreCleanedOnSave() throws {
        let f = try Fixture()
        let list = try f.organization.createList(name: "  Cafe\u{301}   list ")
        #expect(list.name == "Café list")
        try f.organization.update(list) { $0.name = " Renamed  list" }
        #expect(list.name == "Renamed list")
        let tag = try f.organization.tag(named: "@CAFÉ")
        #expect(try f.organization.tag(named: "cafe").id == tag.id)
    }
}

// MARK: - Sheet selectors

extension QuickAddTests {
    @Test func picksBeatContextDefaults() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let work = try f.organization.createList(name: "Work")
        let task = try add(
            "call plumber", in: f,
            placement: NewTaskPlacement(listID: home.id, dueDay: today, priority: .low),
            picks: QuickAddPicks(list: .list(work.id), day: .day(today.adding(days: 3)), priority: .high))
        #expect(task.list?.id == work.id)
        #expect(task.dueDay == "2026-12-04")
        #expect(task.priorityLevel == .high)
    }

    @Test func pickedInboxAndNoDateClearContext() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let task = try add(
            "call plumber", in: f, placement: NewTaskPlacement(listID: home.id, dueDay: today, dueMinute: 600),
            picks: QuickAddPicks(list: .inbox, day: .noDate))
        #expect(task.list == nil)
        #expect(task.dueDay == nil)
        #expect(task.dueMinute == nil)
    }

    @Test func typedValuesBeatPicks() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let work = try f.organization.createList(name: "Work")
        let task = try add(
            "call plumber tomorrow #Home !1", in: f,
            picks: QuickAddPicks(list: .list(work.id), day: .day(today.adding(days: 5)), priority: .high))
        #expect(task.list?.id == home.id)
        #expect(task.dueDay == "2026-12-02")
        #expect(task.priorityLevel == .low)
    }

    @Test func typedTimeKeepsPickedDay() throws {
        let f = try Fixture()
        let task = try add("call plumber at 3pm", in: f, picks: QuickAddPicks(day: .day(today.adding(days: 2))))
        #expect(task.dueDay == "2026-12-03")
        #expect(task.dueMinute == 15 * 60)
    }

    @Test func pickedTagsAddToTypedOnes() throws {
        let f = try Fixture()
        let errand = try f.organization.tag(named: "errand")
        let work = try f.organization.tag(named: "work")
        let task = try add(
            "buy stamps @work", in: f, picks: QuickAddPicks(tagIDs: [work.id, errand.id]))
        #expect(Set((task.tags ?? []).map(\.name)) == ["work", "errand"])
    }

    @Test func removingTokensTidiesSpaces() {
        var draft = QuickAddDraft(text: "#Home call plumber !2 tomorrow")
        let parsed = draft.parse(context: parserContext)
        draft.remove(parsed.tokens.filter { $0.kind == .list || $0.kind == .priority })
        #expect(draft.text == "call plumber tomorrow")
    }
}
