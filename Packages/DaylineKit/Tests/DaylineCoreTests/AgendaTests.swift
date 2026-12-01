import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// Agenda merge and timeline layout (PROJECT.md §5.7). New York, Tuesday 1 December 2026.
struct AgendaTests {
    let ny = calendar("America/New_York")
    let dec1 = LocalDay("2026-12-01")!
    var week: [LocalDay] { (0..<7).map { dec1.adding(days: $0) } }
    let info = CalendarInfo(id: "c", title: "Work", colorHex: "#FF0000", sourceTitle: "iCloud")

    func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false, title: String = "E") -> AgendaEvent {
        AgendaEvent(
            EventRecord(
                externalID: id, title: title, start: instant(start), end: instant(end), isAllDay: allDay,
                calendarID: "c"),
            calendar: info, calendar: ny)
    }

    func task(_ title: String, _ day: String, minute: Int? = nil, duration: Int? = nil) -> AgendaTask {
        AgendaTask(id: UUID(), title: title, dueDay: LocalDay(day)!, dueMinute: minute, durationMinutes: duration)
    }

    func merge(
        tasks: [AgendaTask] = [], events: [AgendaEvent] = [], dismissed: Set<DismissalKey> = [],
        showDismissed: Bool = false
    ) -> [AgendaDay] {
        AgendaMerge.days(
            week, tasks: tasks, events: events, dismissed: dismissed, showDismissed: showDismissed, calendar: ny)
    }

    // MARK: Merge

    @Test func tasksGoToTheirDayAllDayOrTimed() {
        let days = merge(tasks: [task("call", "2026-12-01"), task("gym", "2026-12-02", minute: 18 * 60)])
        #expect(days[0].allDay.map(\.title) == ["call"])
        #expect(days[1].timed.map(\.title) == ["gym"])
        #expect(days[1].timed[0].endMinute == 18 * 60 + 30, "default duration 30 min (D13)")
    }

    @Test func taskDurationIsUsedAndCappedAtMidnight() {
        let days = merge(tasks: [task("long", "2026-12-01", minute: 23 * 60, duration: 180)])
        #expect(days[0].timed[0].startMinute == 23 * 60)
        #expect(days[0].timed[0].endMinute == 24 * 60)
    }

    @Test func tasksOutsideTheRangeAreIgnored() {
        let empty = merge(tasks: [task("x", "2026-12-20")]).allSatisfy { $0.isEmpty }
        #expect(empty)
    }

    @Test func timedEventsUseLocalMinutes() {
        let days = merge(events: [event("a", "2026-12-01T09:30:00-05:00", "2026-12-01T10:15:00-05:00")])
        #expect(days[0].timed[0].startMinute == 570)
        #expect(days[0].timed[0].endMinute == 615)
    }

    @Test func multiDayTimedEventIsClippedPerDay() {
        let days = merge(events: [event("trip", "2026-12-01T22:00:00-05:00", "2026-12-03T02:00:00-05:00")])
        #expect(days[0].timed[0].startMinute == 22 * 60)
        #expect(days[0].timed[0].endMinute == 24 * 60)
        #expect(days[1].timed[0].startMinute == 0)
        #expect(days[1].timed[0].endMinute == 24 * 60)
        #expect(days[2].timed[0].endMinute == 120)
        #expect(days[3].isEmpty)
        #expect(Set(days[0...2].map { $0.timed[0].id }).count == 3, "each day's piece has its own id")
    }

    @Test func eventEndingAtMidnightStaysOnItsDay() {
        let days = merge(events: [event("late", "2026-12-01T23:00:00-05:00", "2026-12-02T00:00:00-05:00")])
        #expect(days[0].timed.count == 1)
        #expect(days[1].isEmpty)
    }

    @Test func allDayEventsCoverEachDayWithAnExclusiveEnd() {
        let days = merge(events: [
            event("conf", "2026-12-02T00:00:00-05:00", "2026-12-04T00:00:00-05:00", allDay: true),
            event("one", "2026-12-01T00:00:00-05:00", "2026-12-02T00:00:00-05:00", allDay: true),
        ])
        #expect(days[0].allDay.map(\.title) == ["E"])
        #expect(days[1].allDay.count == 1)
        #expect(days[2].allDay.count == 1)
        #expect(days[3].isEmpty)
    }

    @Test func dismissedEventsAreHiddenOrDimmed() {
        let e = event("x", "2026-12-01T09:00:00-05:00", "2026-12-01T10:00:00-05:00")
        #expect(merge(events: [e], dismissed: [e.id])[0].isEmpty)
        let shown = merge(events: [e], dismissed: [e.id], showDismissed: true)[0].timed[0]
        #expect(shown.kind == .event(e, isDismissed: true))
    }

    @Test func dismissingOneOccurrenceKeepsTheOthers() {
        let mon = event("weekly", "2026-12-01T09:00:00-05:00", "2026-12-01T10:00:00-05:00")
        let next = event("weekly", "2026-12-03T09:00:00-05:00", "2026-12-03T10:00:00-05:00")
        let days = merge(events: [mon, next], dismissed: [mon.id])
        #expect(days[0].isEmpty)
        #expect(days[2].timed.count == 1)
    }

    @Test func sortsAllDayAndTimedByStartThenTitle() {
        let days = merge(
            tasks: [
                task("b", "2026-12-01", minute: 600), task("a", "2026-12-01", minute: 600), task("z", "2026-12-01"),
            ],
            events: [event("e", "2026-12-01T08:00:00-05:00", "2026-12-01T08:30:00-05:00", title: "early")])
        #expect(days[0].timed.map(\.title) == ["early", "a", "b"])
        #expect(days[0].allDay.map(\.title) == ["z"])
    }

    // MARK: Layout

    func items(_ spans: [(String, Int, Int)]) -> [AgendaItem] {
        spans.map { name, start, end in
            AgendaItem(kind: .task(task(name, "2026-12-01")), day: dec1, startMinute: start, endMinute: end)
        }
    }

    /// Name → [column, columnCount].
    func columns(_ spans: [(String, Int, Int)]) -> [String: [Int]] {
        let all = items(spans)
        let names = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.title) })
        return Dictionary(
            uniqueKeysWithValues: TimelineLayout.layout(all).map { (names[$0.id]!, [$0.column, $0.columnCount]) })
    }

    @Test func singleItemTakesTheWholeWidth() {
        #expect(columns([("a", 60, 120)])["a"] == [0, 1])
    }

    @Test func separateItemsDontShare() {
        let c = columns([("a", 60, 120), ("b", 120, 180)])
        #expect(c["a"] == [0, 1])
        #expect(c["b"] == [0, 1], "touching isn't overlapping")
    }

    @Test func twoOverlappingItemsSplitInHalf() {
        let c = columns([("a", 60, 120), ("b", 90, 150)])
        #expect(c["a"] == [0, 2])
        #expect(c["b"] == [1, 2])
    }

    @Test func threeWayOverlap() {
        let c = columns([("a", 60, 180), ("b", 70, 120), ("c", 80, 130)])
        #expect(c["a"] == [0, 3])
        #expect(c["b"] == [1, 3])
        #expect(c["c"] == [2, 3])
    }

    @Test func freedColumnsAreReused() {
        // a spans; b ends; c starts after b and reuses column 1.
        let c = columns([("a", 60, 240), ("b", 60, 90), ("c", 120, 150)])
        #expect(c["b"] == [1, 2])
        #expect(c["c"] == [1, 2])
    }

    @Test func clustersAreIndependent() {
        let c = columns([("a", 60, 120), ("b", 90, 150), ("c", 300, 360)])
        #expect(c["c"] == [0, 1])
        #expect(c["a"]?[1] == 2)
    }

    @Test func chainedOverlapsFormOneCluster() {
        // a–b overlap, b–c overlap, a–c don't: still one cluster, two columns.
        let c = columns([("a", 0, 60), ("b", 30, 90), ("c", 60, 120)])
        #expect(c["a"] == [0, 2])
        #expect(c["b"] == [1, 2])
        #expect(c["c"] == [0, 2])
    }

    @Test func longerItemTakesTheFirstColumnOnATie() {
        let c = columns([("short", 60, 90), ("long", 60, 180)])
        #expect(c["long"] == [0, 2])
        #expect(c["short"] == [1, 2])
    }

    @Test func shortItemsAreStretchedToTheMinimum() {
        let frame = TimelineLayout.layout(items([("tiny", 60, 65)]))[0]
        #expect(frame.endMinute == 75)
    }

    @Test func stretchedItemsCanCauseOverlap() {
        // 60–65 stretched to 75 overlaps 70–90.
        let c = columns([("tiny", 60, 65), ("next", 70, 90)])
        #expect(c["tiny"]?[1] == 2)
    }

    @Test func allDayItemsAreLeftOut() {
        let item = AgendaItem(kind: .task(task("x", "2026-12-01")), day: dec1, startMinute: nil, endMinute: nil)
        #expect(TimelineLayout.layout([item]).isEmpty)
    }

    @Test func manyItemsAllGetFrames() {
        let spans = (0..<200).map { ("t\($0)", ($0 * 7) % 1380, ($0 * 7) % 1380 + 45) }
        let frames = TimelineLayout.layout(items(spans))
        #expect(frames.count == 200)
        let inBounds = frames.allSatisfy { $0.column < $0.columnCount }
        #expect(inBounds)
        // No two items in the same column overlap.
        for a in frames {
            for b in frames where a.id < b.id && a.column == b.column && a.columnCount == b.columnCount {
                #expect(a.endMinute <= b.startMinute || b.endMinute <= a.startMinute)
            }
        }
    }

    // MARK: Ranges and geometry

    @Test(arguments: [
        (AgendaMode.day, 1, "2026-12-01"), (.threeDay, 3, "2026-12-01"), (.week, 7, "2026-11-29"),
        (.month, 42, "2026-11-29"), (.list, 30, "2026-12-01"),
    ])
    func rangeDays(_ mode: AgendaMode, _ count: Int, _ first: String) {
        let days = AgendaRange.days(for: mode, anchor: dec1, firstWeekday: 1)
        #expect(days.count == count)
        #expect(days.first?.string == first)
    }

    @Test func weekFollowsTheWeekStart() {
        #expect(AgendaRange.days(for: .week, anchor: dec1, firstWeekday: 2).first?.string == "2026-11-30")
    }

    @Test(arguments: [
        (AgendaMode.day, 1, "2026-12-02"), (.threeDay, -1, "2026-11-28"), (.week, 1, "2026-12-08"),
        (.month, 1, "2027-01-01"),
    ])
    func steps(_ mode: AgendaMode, _ direction: Int, _ expected: String) {
        #expect(AgendaRange.step(mode, anchor: dec1, by: direction).string == expected)
    }

    @Test func dragSnapsToFifteenMinutes() {
        #expect(AgendaGeometry.minute(atY: 9.2 * 60, hourHeight: 60) == 9 * 60 + 15, "9:12 snaps to 9:15")
        #expect(AgendaGeometry.minute(atY: 9.1 * 60, hourHeight: 60) == 9 * 60, "9:06 snaps to 9:00")
        #expect(AgendaGeometry.minute(atY: -50, hourHeight: 60) == 0)
        #expect(AgendaGeometry.minute(atY: 2000, hourHeight: 60) == 1425)
        #expect(AgendaGeometry.moved(start: 600, byMinutes: 22) == 615)
        #expect(AgendaGeometry.moved(start: 1400, byMinutes: 120) == 1425)
    }

    @Test func resizeKeepsAtLeastOneStepAndStopsAtMidnight() {
        #expect(AgendaGeometry.resized(start: 600, duration: 30, byMinutes: 37) == 60)
        #expect(AgendaGeometry.resized(start: 600, duration: 30, byMinutes: -100) == 15)
        #expect(AgendaGeometry.resized(start: 1380, duration: 30, byMinutes: 300) == 60)
    }
}

@MainActor
struct AgendaPlacementTests {
    @Test func placingKeepsDurationOnlyWithATime() throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "x", dueDay: LocalDay("2026-12-01")!)
        try f.tasks.place(task, on: LocalDay("2026-12-02")!, at: TimeOfDay(hour: 14), durationMinutes: 45)
        #expect(task.dueDay == "2026-12-02")
        #expect(task.dueMinute == 840)
        #expect(task.durationMinutes == 45)
        try f.tasks.place(task, on: LocalDay("2026-12-02")!, at: nil, durationMinutes: 45)
        #expect(task.durationMinutes == nil)
    }

    @Test func clickedSlotTimeFillsQuickAdd() throws {
        let context = ParserContextFactory.make()
        let placement = NewTaskPlacement(dueDay: LocalDay("2026-12-03")!, dueMinute: 14 * 60 + 30)
        let plain = QuickAddPlan(
            parsed: QuickAddDraft(text: "review").parse(context: context), placement: placement, catalog: .empty)
        #expect(plain.dueDay?.string == "2026-12-03")
        #expect(plain.dueTime == TimeOfDay(hour: 14, minute: 30))
        let timed = QuickAddPlan(
            parsed: QuickAddDraft(text: "review 9am").parse(context: context), placement: placement, catalog: .empty)
        #expect(timed.dueTime == TimeOfDay(hour: 9), "typed time wins")
    }
}

enum ParserContextFactory {
    static func make() -> ParserContext {
        ParserContext(now: instant("2026-12-01T10:00:00-05:00"), calendar: calendar("America/New_York"))
    }
}
