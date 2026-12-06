import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// The Timeline widget: the rest of the day's timeline, fitted to the widget.
struct TimelineWidgetDataTests {
    let dec1 = LocalDay("2026-12-01")!

    func timed(_ title: String, _ start: Int, _ end: Int) -> AgendaItem {
        let task = AgendaTask(id: UUID(), title: title, dueDay: dec1, dueMinute: start, durationMinutes: end - start)
        return AgendaItem(kind: .task(task), day: dec1, startMinute: start, endMinute: end)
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

    /// 9–10, 13–14, 16–17.
    var day: AgendaDay {
        AgendaDay(
            day: dec1, allDay: [],
            timed: [timed("A", 9 * 60, 10 * 60), timed("B", 13 * 60, 14 * 60), timed("C", 16 * 60, 17 * 60)])
    }

    func content(now: Int?, lines: Int = 10, showsGaps: Bool = true) -> TimelineWidgetContent {
        TimelineWidgetContent(DayTimeline(day, nowMinute: now), nowMinute: now, lines: lines, showsGaps: showsGaps)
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
