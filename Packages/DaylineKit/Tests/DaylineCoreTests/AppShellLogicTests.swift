import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

struct DeepLinkTests {
    static let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!

    @Test(arguments: [
        ("dayline://today", DeepLink.today),
        ("DAYLINE://TODAY", DeepLink.today),
        ("dayline://new", DeepLink.newTask),
        ("dayline://timeline", DeepLink.timeline),
        ("dayline://list/6F9619FF-8B86-D011-B42D-00C04FC964FF", DeepLink.list(id)),
        ("dayline://task/6f9619ff-8b86-d011-b42d-00c04fc964ff", DeepLink.task(id)),
        ("dayline://task/6F9619FF-8B86-D011-B42D-00C04FC964FF/", DeepLink.task(id)),
    ])
    func parses(_ raw: String, _ expected: DeepLink) {
        #expect(DeepLink(url: URL(string: raw)!) == expected)
    }

    @Test(arguments: [
        "https://today", "dayline://", "dayline://list", "dayline://list/not-a-uuid", "dayline://tomorrow",
        "dayline://task/6F9619FF-8B86-D011-B42D-00C04FC964FF/extra", "dayline://today/now", "dayline://new/task",
        "dayline://timeline/today",
    ])
    func rejects(_ raw: String) {
        #expect(DeepLink(url: URL(string: raw)!) == nil)
    }

    @Test(arguments: [DeepLink.today, .timeline, .list(id), .task(id), .newTask])
    func roundTrips(_ link: DeepLink) {
        #expect(DeepLink(url: link.url) == link)
    }
}

struct NavigationTests {
    @Test func selectionIsCodable() throws {
        for selection in SmartList.allCases.map(SidebarSelection.smart) + [.list(UUID()), .tag(UUID())] {
            let data = try JSONEncoder().encode(selection)
            #expect(try JSONDecoder().decode(SidebarSelection.self, from: data) == selection)
        }
    }

    @Test func onlyInboxAndTodayShowCounts() {
        #expect(SmartList.allCases.filter(\.showsCount) == [.inbox, .today])
    }

    @Test func newTaskPlacementFollowsTheSelection() {
        let today = LocalDay("2026-12-01")!
        let id = UUID()
        #expect(NewTaskPlacement.for(.smart(.today), today: today) == NewTaskPlacement(dueDay: today))
        #expect(
            NewTaskPlacement.for(.smart(.upcoming), today: today) == NewTaskPlacement(dueDay: today.adding(days: 1)))
        #expect(NewTaskPlacement.for(.list(id), today: today) == NewTaskPlacement(listID: id))
        #expect(NewTaskPlacement.for(.tag(id), today: today) == NewTaskPlacement(tagID: id))
        for selection in [SidebarSelection.smart(.inbox), .smart(.all), .smart(.completed)] {
            #expect(NewTaskPlacement.for(selection, today: today) == NewTaskPlacement())
        }
        #expect(NewTaskPlacement.for(nil, today: today) == NewTaskPlacement())
    }

    /// The iPhone sidebar's "+" adds to the list or tag on screen, else the Inbox (never "due today").
    @Test func sidebarButtonAddsToTheSelectedListOrTag() {
        var settings = DaylineSettings()
        settings.defaultPriority = .high
        settings.defaultListID = UUID()
        let id = UUID()
        #expect(
            NewTaskPlacement.sidebarButton(.list(id), settings: settings)
                == NewTaskPlacement(listID: id, priority: .high))
        #expect(
            NewTaskPlacement.sidebarButton(.tag(id), settings: settings)
                == NewTaskPlacement(tagID: id, priority: .high))
        for selection in [SidebarSelection.smart(.today), .smart(.inbox), .agenda, nil] {
            #expect(NewTaskPlacement.sidebarButton(selection, settings: settings) == NewTaskPlacement(priority: .high))
        }
    }

    @Test(arguments: [
        ("🧹 Chores", "🧹", "Chores"), ("📚Reading", "📚", "Reading"), ("Errands", nil, "Errands"),
        ("❤️ Health", "❤️", "Health"), ("1st things", nil, "1st things"), ("#hash", nil, "#hash"),
        ("🎉", "🎉", "🎉"), ("👩‍💻 Work", "👩‍💻", "Work"), ("", nil, ""),
    ])
    func splitsLeadingEmoji(_ name: String, _ emoji: String?, _ title: String) {
        let split = NameIcon.split(name)
        #expect(split.emoji == emoji)
        #expect(split.title == title)
    }

    @Test func appearanceRawValuesAreStable() {
        #expect(AppearancePreference.allCases.map(\.rawValue) == ["system", "light", "dark"])
    }

    @Test(arguments: [
        ("Buy Milk", "", "milk", true), ("Café run", "", "cafe", true), ("x", "call the BANK", "bank", true),
        ("x", "", "  ", true), ("Groceries", "eggs", "dentist", false), ("ｆｕｌｌ", "", "full", true),
    ])
    func searchMatching(_ title: String, _ notes: String, _ query: String, _ expected: Bool) {
        #expect(TaskSearch.matches(title: title, notes: notes, query: query) == expected)
    }
}

struct RolloverClockTests {
    let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    @Test(arguments: [
        ("2026-12-01T10:00:00-05:00", 4, "2026-12-02T04:00:00-05:00"),
        ("2026-12-02T01:30:00-05:00", 4, "2026-12-02T04:00:00-05:00"),
        ("2026-12-02T04:00:00-05:00", 4, "2026-12-03T04:00:00-05:00"),
        ("2026-12-01T23:59:00-05:00", 0, "2026-12-02T00:00:00-05:00"),
        // DST starts 8 Mar 2026: 04:00 exists (EDT), so the boundary is 04:00-04:00.
        ("2026-03-07T12:00:00-05:00", 4, "2026-03-08T04:00:00-04:00"),
        // A 02:00 rollover falls in the skipped hour and resolves to 03:00 EDT.
        ("2026-03-07T12:00:00-05:00", 2, "2026-03-08T03:00:00-04:00"),
        // DST ends 1 Nov 2026: the day is 25 hours long.
        ("2026-10-31T12:00:00-04:00", 4, "2026-11-01T04:00:00-05:00"),
    ])
    func nextBoundary(_ now: String, _ hour: Int, _ expected: String) {
        let next = RolloverClock.nextBoundary(after: instant(now), calendar: newYork, dayEndsAtHour: hour)
        #expect(next == instant(expected))
        #expect(next > instant(now))
        #expect(
            LogicalDay.today(now: next, calendar: newYork, dayEndsAtHour: hour)
                == LogicalDay.today(now: instant(now), calendar: newYork, dayEndsAtHour: hour).adding(days: 1))
    }
}

@MainActor
struct GroupingAndQueryTests {
    let today = LocalDay("2026-12-01")!

    @Test func splitTodayAndGroupByDay() throws {
        let f = try Fixture()
        try f.tasks.create(title: "old", dueDay: today.adding(days: -3))
        try f.tasks.create(title: "today b", dueDay: today)
        try f.tasks.create(title: "later", dueDay: today.adding(days: 2))
        try f.tasks.create(title: "today a", dueDay: today)
        try f.tasks.create(title: "undated")
        let tasks = try f.context.fetch(FetchDescriptor<TodoTask>(sortBy: [SortDescriptor(\.sortOrder)]))

        let split = TaskGrouping.splitToday(tasks, today: today)
        #expect(split.overdue.map(\.title) == ["old"])
        #expect(split.today.map(\.title) == ["today b", "today a"])

        let groups = TaskGrouping.byDay(tasks)
        #expect(groups.map(\.id) == ["2026-11-28", "2026-12-01", "2026-12-03"])
        #expect(groups[1].tasks.map(\.title) == ["today b", "today a"])
    }

    @Test func unscheduledIsOpenUndatedNewestFirst() throws {
        let f = try Fixture()
        let old = try f.tasks.create(title: "old undated")
        old.createdAt = Date(timeIntervalSince1970: 0)
        try f.tasks.create(title: "new undated")
        try f.tasks.create(title: "dated", dueDay: today)
        let done = try f.tasks.create(title: "done undated")
        done.isCompleted = true
        try f.context.save()
        let titles = try f.context.fetch(TaskQueries.unscheduled()).map(\.title)
        #expect(titles == ["new undated", "old undated"])
        #expect(try f.context.fetch(TaskQueries.unscheduled(limit: 1)).count == 1)
    }

    @Test func filterByTag() throws {
        let f = try Fixture()
        let work = DaylineModels.Tag(name: "work")
        f.context.insert(work)
        let tagged = try f.tasks.create(title: "tagged")
        tagged.tags = [work]
        try f.tasks.create(title: "plain")
        let tasks = try f.context.fetch(FetchDescriptor<TodoTask>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(TaskSearch.filter(tasks, tagID: work.id).map(\.title) == ["tagged"])
        #expect(TaskSearch.filter(tasks, tagID: nil).count == 2)
        #expect(TaskSearch.filter(tasks, tagID: UUID()).isEmpty)
    }

    @Test func sortOptions() throws {
        let f = try Fixture()
        try f.tasks.create(title: "a undated low", priority: .low)
        try f.tasks.create(title: "b later high", dueDay: today.adding(days: 3), priority: .high)
        try f.tasks.create(title: "c today timed", dueDay: today, dueTime: TimeOfDay(hour: 9))
        try f.tasks.create(title: "d today all-day high", dueDay: today, priority: .high)
        let tasks = try f.context.fetch(FetchDescriptor<TodoTask>())

        #expect(TaskSort.manual.sorted(tasks).map(\.title.first) == ["a", "b", "c", "d"])
        #expect(TaskSort.dueDate.sorted(tasks).map(\.title.first) == ["d", "c", "b", "a"])
        #expect(TaskSort.priority.sorted(tasks).map(\.title.first) == ["b", "d", "a", "c"])
    }

    @Test func descriptorForEverySelection() throws {
        let f = try Fixture()
        let home = try f.organization.createList(name: "Home")
        let urgent = try f.organization.tag(named: "urgent")
        try f.tasks.create(title: "inbox today", dueDay: today)
        try f.tasks.create(title: "home soon", list: home, dueDay: today.adding(days: 3), tags: [urgent])
        try f.tasks.create(title: "home later", list: home, dueDay: today.adding(days: 30))
        let done = try f.tasks.create(title: "done")
        try f.tasks.complete(done)

        func titles(_ selection: SidebarSelection) throws -> Set<String> {
            Set(try f.context.fetch(TaskQueries.descriptor(for: selection, today: today)).map(\.title))
        }
        #expect(try titles(.smart(.inbox)) == ["inbox today"])
        #expect(try titles(.smart(.today)) == ["inbox today"])
        #expect(try titles(.smart(.upcoming)) == ["inbox today", "home soon"])
        #expect(try titles(.smart(.all)) == ["inbox today", "home soon", "home later"])
        #expect(try titles(.smart(.completed)) == ["done"])
        #expect(try titles(.list(home.id)) == ["home soon", "home later"])
        #expect(try titles(.tag(urgent.id)) == ["home soon"])
        #expect(try titles(.list(UUID())) == [])
        #expect(home.openTaskCount == 2)
    }

    @Test func folderVisibleListsSkipArchivedAndSort() throws {
        let f = try Fixture()
        let folder = try f.organization.createFolder(name: "Home")
        let b = try f.organization.createList(name: "b", folder: folder)
        let a = try f.organization.createList(name: "a", folder: folder)
        try f.organization.reorder(a, to: 0, in: [b, a])
        let archived = try f.organization.createList(name: "old", folder: folder)
        try f.organization.update(archived) { $0.isArchived = true }
        #expect(folder.visibleLists.map(\.name) == ["a", "b"])
    }
}

struct NameIconTests {
    @Test(
        arguments: [
            ("🧹 Chores", "🧺", "🧺 Chores"), ("Chores", "🧺", "🧺 Chores"), ("🧹 Chores", nil, "Chores"),
            ("Chores", nil, "Chores"), ("🧹", "🧺", "🧺"), ("🧹", nil, ""), ("  🧹 Chores ", "👨‍👩‍👧", "👨‍👩‍👧 Chores"),
        ] as [(String, String?, String)])
    func replacesTheLeadingEmoji(name: String, emoji: String?, expected: String) {
        #expect(NameIcon.replacingEmoji(in: name, with: emoji) == expected)
    }

    @Test func lastEmojiIgnoresText() {
        #expect(NameIcon.lastEmoji(in: "🧹🧺") == "🧺")
        #expect(NameIcon.lastEmoji(in: "abc") == nil)
        #expect(NameIcon.lastEmoji(in: "x🏠y") == "🏠")
        #expect(NameIcon.lastEmoji(in: "") == nil)
    }
}

struct ScheduleDraftEndTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let dec1 = LocalDay("2026-12-01")!

    func draft(_ rule: RecurrenceRule) -> ScheduleDraft {
        ScheduleDraft(dueDay: dec1, recurrence: rule)
    }

    @Test func upcomingHonoursEnds() {
        var until = RecurrenceRule.daily
        until.end = .until(LocalDay("2026-12-03")!)
        #expect(draft(until).upcomingOccurrences(calendar: calendar).map(\.string) == ["2026-12-02", "2026-12-03"])
        var count = RecurrenceRule.daily
        count.end = .count(2)
        #expect(draft(count).upcomingOccurrences(calendar: calendar).map(\.string) == ["2026-12-02"])
        var completion = RecurrenceRule.daily
        completion.mode = .fromCompletion
        #expect(draft(completion).upcomingOccurrences(calendar: calendar).isEmpty)
    }

    @Test func presetsAndDayChangesKeepModeAndEnd() {
        var rule = RecurrenceRule.weekly(on: [.tuesday])
        rule.mode = .fromCompletion
        rule.end = .count(5)
        var schedule = draft(rule)
        #expect(schedule.preset(today: dec1) == .weekly)
        schedule.setDay(LocalDay("2026-12-03")!)
        #expect(schedule.recurrence?.weekdays == [.thursday])
        #expect(schedule.recurrence?.mode == .fromCompletion)
        #expect(schedule.recurrence?.end == .count(5))
        schedule.applyPreset(.daily, today: dec1, calendar: calendar)
        #expect(schedule.recurrence?.frequency == .daily)
        #expect(schedule.recurrence?.end == .count(5))
    }
}
