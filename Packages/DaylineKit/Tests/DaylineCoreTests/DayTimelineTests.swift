import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// Agenda → Timeline: one day as items, free gaps and a now marker.
struct DayTimelineTests {
    let dec1 = LocalDay("2026-12-01")!

    func timed(_ title: String, _ start: Int, _ end: Int) -> AgendaItem {
        let task = AgendaTask(id: UUID(), title: title, dueDay: dec1, dueMinute: start, durationMinutes: end - start)
        return AgendaItem(kind: .task(task), day: dec1, startMinute: start, endMinute: end)
    }

    func untimed(_ title: String) -> AgendaItem {
        let task = AgendaTask(id: UUID(), title: title, dueDay: dec1, dueMinute: nil, durationMinutes: nil)
        return AgendaItem(kind: .task(task), day: dec1, startMinute: nil, endMinute: nil)
    }

    /// Compact description: "Title", "gap 60", "now 540".
    func describe(_ timeline: DayTimeline) -> [String] {
        timeline.entries.map { entry in
            switch entry {
            case .item(let item): item.title
            case .gap(let start, let end): "gap \(end - start)"
            case .now(let minute): "now \(minute)"
            }
        }
    }

    @Test func gapsBetweenItemsAndAnytimeTasks() {
        let day = AgendaDay(
            day: dec1, allDay: [untimed("Call mom")],
            timed: [timed("Lunch", 12 * 60, 13 * 60), timed("Standup", 9 * 60, 9 * 60 + 15)])
        let timeline = DayTimeline(day)
        #expect(describe(timeline) == ["Standup", "gap 165", "Lunch"])
        #expect(timeline.anytime.map(\.title) == ["Call mom"])
        #expect(timeline.allDay.isEmpty)
    }

    @Test func overlapsAndShortGapsDontMakeGaps() {
        let day = AgendaDay(
            day: dec1, allDay: [],
            timed: [
                timed("A", 9 * 60, 11 * 60), timed("B", 10 * 60, 10 * 60 + 30), timed("C", 11 * 60 + 10, 12 * 60),
            ])
        #expect(describe(DayTimeline(day)) == ["A", "B", "C"])
    }

    @Test func nowSplitsAGap() {
        let day = AgendaDay(day: dec1, allDay: [], timed: [timed("A", 9 * 60, 10 * 60), timed("B", 13 * 60, 14 * 60)])
        #expect(describe(DayTimeline(day, nowMinute: 11 * 60)) == ["A", "gap 60", "now 660", "gap 120", "B"])
    }

    @Test func nowBeforeDuringAndAfterTheDay() {
        let day = AgendaDay(day: dec1, allDay: [], timed: [timed("A", 9 * 60, 10 * 60), timed("B", 13 * 60, 14 * 60)])
        #expect(describe(DayTimeline(day, nowMinute: 7 * 60)) == ["now 420", "gap 120", "A", "gap 180", "B"])
        #expect(describe(DayTimeline(day, nowMinute: 9 * 60 + 30)) == ["A", "gap 180", "now 570", "B"])
        #expect(describe(DayTimeline(day, nowMinute: 20 * 60)) == ["A", "gap 180", "B", "now 1200"])
        let empty = AgendaDay(day: dec1, allDay: [], timed: [])
        #expect(describe(DayTimeline(empty, nowMinute: 600)) == ["now 600"])
        #expect(describe(DayTimeline(empty)) == [])
    }

    @Test(arguments: [(45, "45m"), (60, "1h"), (90, "1h 30m"), (125, "2h 5m")])
    func durationText(minutes: Int, text: String) {
        #expect(DayTimeline.durationText(minutes: minutes) == text)
    }

    @Test func timelineModeShowsOneDayAndStepsByDay() {
        #expect(AgendaRange.days(for: .timeline, anchor: dec1, firstWeekday: 1) == [dec1])
        #expect(AgendaRange.step(.timeline, anchor: dec1, by: -1) == LocalDay("2026-11-30"))
        #expect(!AgendaMode.timeline.isTimeGrid)
    }

    @Test(arguments: [(0.0, 0), (10.0, 0), (12.0, 15), (-12.0, -15), (44.0, 30), (-100.0, -75)])
    func dragStepsAreFifteenMinutes(points: Double, minutes: Int) {
        #expect(AgendaGeometry.steppedMinutes(forDrag: points) == minutes)
    }

    @Test func steppedDragClampsWithinTheDay() {
        let late = AgendaGeometry.moved(start: 23 * 60, byMinutes: AgendaGeometry.steppedMinutes(forDrag: 500))
        #expect(late == 24 * 60 - 15)
        let early = AgendaGeometry.moved(start: 30, byMinutes: AgendaGeometry.steppedMinutes(forDrag: -500))
        #expect(early == 0)
    }
}
