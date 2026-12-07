import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// The Timeline widget: the rest of the day's timeline, fitted to the widget.
struct TimelineWidgetDataTests {
    let dec1 = LocalDay("2026-12-01")!

    func timed(_ title: String, _ start: Int, _ end: Int, done: Bool = false) -> AgendaItem {
        let task = AgendaTask(
            id: UUID(), title: title, dueDay: dec1, dueMinute: start, durationMinutes: end - start, isCompleted: done)
        return AgendaItem(kind: .task(task), day: dec1, startMinute: start, endMinute: end)
    }

    func untimed(_ title: String, on day: LocalDay? = nil, done: Bool = false) -> AgendaItem {
        let day = day ?? dec1
        let task = AgendaTask(id: UUID(), title: title, dueDay: day, isCompleted: done)
        return AgendaItem(kind: .task(task), day: day, startMinute: nil, endMinute: nil)
    }

    /// The widget reads only the item's minutes, so the record's own dates don't matter here.
    func event(_ title: String, _ start: Int, _ end: Int) -> AgendaItem {
        let at = Date(timeIntervalSince1970: 0)
        let record = EventRecord(externalID: title, title: title, start: at, end: at, isAllDay: false, calendarID: "c")
        let info = CalendarInfo(id: "c", title: "Work", colorHex: "#FF0000", sourceTitle: "iCloud")
        return AgendaItem(
            kind: .event(
                AgendaEvent(record, calendar: info, calendar: Calendar(identifier: .gregorian)), isDismissed: false),
            day: dec1, startMinute: start, endMinute: end)
    }

    func describe(_ content: TimelineWidgetContent) -> [String] {
        content.rows.map { entry in
            switch entry {
            case .item(let item): item.title
            case .gap(let start, let end): "gap \(end - start)"
            case .now(let minute): "now \(minute)"
            }
        }
    }

    /// Events 9–10, 13–14, 16–17.
    var day: AgendaDay {
        AgendaDay(
            day: dec1, allDay: [],
            timed: [event("A", 9 * 60, 10 * 60), event("B", 13 * 60, 14 * 60), event("C", 16 * 60, 17 * 60)])
    }

    func content(
        _ day: AgendaDay? = nil, now: Int?, lines: Int = 10, showsGaps: Bool = true, overdue: [AgendaItem] = []
    ) -> TimelineWidgetContent {
        TimelineWidgetContent(
            DayTimeline(day ?? self.day, nowMinute: now), nowMinute: now, lines: lines, showsGaps: showsGaps,
            overdue: overdue)
    }

    @Test func finishedItemsDropOff() {
        let content = content(now: 11 * 60)
        #expect(describe(content) == ["now 660", "gap 120", "B", "gap 120", "C"])
        #expect(content.finished == 1)
        #expect(content.more == 0)
        #expect(content.hasUpcoming)
    }

    /// The timeline puts now after the next gap when it falls inside an item; the widget puts it right after it.
    @Test func nowFollowsTheItemUnderWay() {
        #expect(describe(content(now: 9 * 60 + 30)) == ["A", "now 570", "gap 180", "B", "gap 120", "C"])
    }

    @Test func beforeTheFirstItem() {
        #expect(describe(content(now: 8 * 60)) == ["now 480", "gap 60", "A", "gap 180", "B", "gap 120", "C"])
    }

    @Test func afterTheLastItem() {
        let content = content(now: 20 * 60)
        #expect(describe(content) == ["now 1200"])
        #expect(content.finished == 3)
        #expect(!content.hasUpcoming)
    }

    @Test func notTodayShowsEverythingWithoutNow() {
        #expect(describe(content(now: nil)) == ["A", "gap 180", "B", "gap 120", "C"])
    }

    /// One line goes to "+N more", the now marker is free, and free time doesn't dangle at the end.
    @Test func fitsTheLines() {
        let fitted = content(now: 8 * 60, lines: 4)
        #expect(describe(fitted) == ["now 480", "gap 60", "A"])
        #expect(fitted.more == 2)
        #expect(describe(content(now: 8 * 60, lines: 7)) == ["now 480", "gap 60", "A", "gap 180", "B", "gap 120", "C"])
    }

    @Test func smallSizeLeavesOutFreeTime() {
        let small = content(now: 8 * 60, lines: 2, showsGaps: false)
        #expect(describe(small) == ["now 480", "A"])
        #expect(small.more == 2)
        #expect(describe(content(now: 8 * 60, lines: 3, showsGaps: false)) == ["now 480", "A", "B", "C"])
    }

    /// A task stays until it's checked off: past its time it keeps its place, ahead of the now marker.
    @Test func lateTasksStay() {
        let tasks = AgendaDay(
            day: dec1, allDay: [],
            timed: [
                timed("Late", 9 * 60, 10 * 60), timed("Done", 10 * 60, 11 * 60, done: true),
                event("B", 13 * 60, 14 * 60),
            ])
        let content = content(tasks, now: 12 * 60)
        #expect(describe(content) == ["Late", "now 720", "gap 60", "B"])
        #expect(content.finished == 1)
        #expect(content.openTasks == 1)
        #expect(content.hasUpcoming)
    }

    /// Late tasks come first, so they keep their rows when the widget is full.
    @Test func lateTasksClaimTheRowsFirst() {
        let tasks = AgendaDay(
            day: dec1, allDay: [],
            timed: [timed("L1", 8 * 60, 9 * 60), timed("L2", 9 * 60, 10 * 60)] + day.timed)
        let small = content(tasks, now: 11 * 60, lines: 3, showsGaps: false)
        #expect(describe(small) == ["L1", "L2", "now 660"])
        #expect(small.more == 2)
    }

    /// The bug report: every timed thing is behind you but tasks are still open. That isn't a clear day.
    @Test func openTasksOffTheTimelineCount() {
        let today = AgendaDay(
            day: dec1, allDay: [untimed("Anytime"), untimed("Anytime done", done: true)], timed: day.timed)
        let content = content(today, now: 20 * 60, overdue: [untimed("Overdue", on: dec1.adding(days: -2))])
        #expect(!content.hasUpcoming)
        #expect(content.finished == 3)
        #expect(content.openTasks == 2)
        #expect(content.untimedOpen.map(\.title) == ["Overdue", "Anytime"])
    }

    @Test func aClearDayHasNoOpenTasks() {
        let done = AgendaDay(day: dec1, allDay: [], timed: [timed("Done", 9 * 60, 10 * 60, done: true)])
        let content = content(done, now: 20 * 60)
        #expect(content.openTasks == 0)
        #expect(content.finished == 1)
    }

    @Test func minuteOfTheDayRunsPastMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let at = { (day: LocalDay, hour: Int, minute: Int) in
            day.date(at: TimeOfDay(hour: hour, minute: minute)!, in: calendar)
        }
        #expect(TimelineWidgetData.minute(of: at(dec1, 9, 30), on: dec1, calendar: calendar) == 570)
        #expect(TimelineWidgetData.minute(of: at(dec1.adding(days: 1), 1, 0), on: dec1, calendar: calendar) == 1500)
    }

    @Test func refreshesOnTheQuarterHourAndAtEachEdge() {
        let short = AgendaDay(day: dec1, allDay: [], timed: [timed("A", 9 * 60 + 10, 9 * 60 + 50)])
        #expect(
            TimelineWidgetData.refreshMinutes(short, from: 9 * 60 + 2, through: 10 * 60)
                == [542, 550, 555, 570, 585, 590, 600])
        #expect(TimelineWidgetData.refreshMinutes(short, from: 600, through: 600) == [600])
    }
}
