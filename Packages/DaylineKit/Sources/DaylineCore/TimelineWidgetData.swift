import DaylineRecurrence
import Foundation

/// The Timeline widget (PROJECT.md §5.10, D49): the rest of today's `DayTimeline`, fitted to a widget. Events that are
/// over drop off; tasks stay until they're checked off, so a late task keeps its place ahead of the now marker (and,
/// being first, its claim on the rows). The item under way stays, the now marker sits right after it, and free time
/// shows between what's left. Pure, so each widget entry can be rebuilt for its own moment.
public struct TimelineWidgetContent: Equatable, Sendable {
    /// All-day calendar events.
    public var allDay: [AgendaItem]
    /// What's still to come, in order: items, free time and the now marker, cut to fit.
    public var rows: [DayTimeline.Entry]
    /// Timed items still to come that didn't fit.
    public var more: Int
    /// Timed items already over today: events that have ended and tasks that are done.
    public var finished: Int
    /// Dated tasks without a time.
    public var anytime: [AgendaItem]
    /// Open tasks due before today.
    public var overdue: [AgendaItem]
    /// Open tasks left today: on the timeline (late ones included), Anytime and overdue. The widget says the day is
    /// clear only when this is zero.
    public var openTasks: Int
    /// Minutes after the day's midnight; nil when the day isn't today.
    public var nowMinute: Int?

    /// Whether any timed item is still to come (or under way).
    public var hasUpcoming: Bool { rows.contains { if case .item = $0 { true } else { false } } || more > 0 }

    /// - Parameters:
    ///   - lines: rows that fit. Items and free time take one each; the now marker is thin and takes none. When
    ///     items are left out, one line goes to the "+N more" row.
    ///   - showsGaps: the small widget has no room for free time.
    ///   - overdue: open tasks due before today, as items.
    public init(
        _ timeline: DayTimeline, nowMinute: Int?, lines: Int, showsGaps: Bool = true, overdue: [AgendaItem] = []
    ) {
        allDay = timeline.allDay
        anytime = timeline.anytime
        self.overdue = overdue
        self.nowMinute = nowMinute

        var upcoming: [DayTimeline.Entry] = []
        var finished = 0
        for entry in timeline.entries {
            switch entry {
            case .item(let item):
                if let now = nowMinute, item.isOver(at: now) {
                    finished += 1
                } else {
                    upcoming.append(entry)
                }
            case .gap(_, let end):
                if let now = nowMinute, end <= now { continue }
                if showsGaps { upcoming.append(entry) }
            case .now:
                continue  // placed below
            }
        }
        if let now = nowMinute {
            // Before the first thing that starts after now: right after the item under way, if any.
            let index = upcoming.firstIndex { Self.start(of: $0) >= now } ?? upcoming.endIndex
            upcoming.insert(.now(minute: now), at: index)
        }

        let total = upcoming.count { if case .item = $0 { true } else { false } }
        var shown: [DayTimeline.Entry] = []
        if upcoming.reduce(0, { $0 + Self.cost($1) }) <= lines {
            shown = upcoming
        } else {
            var used = 0
            for entry in upcoming {
                guard used + Self.cost(entry) <= lines - 1 else { break }
                shown.append(entry)
                used += Self.cost(entry)
            }
        }
        // Free time is only worth showing between things.
        while let last = shown.last, case .gap = last { shown.removeLast() }
        rows = shown
        more = total - shown.count { if case .item = $0 { true } else { false } }
        self.finished = finished
        openTasks =
            upcoming.count { if case .item(let item) = $0 { item.isOpenTask } else { false } }
            + anytime.count(where: \.isOpenTask) + overdue.count(where: \.isOpenTask)
    }

    /// Open tasks off the timeline, overdue first: what to check off when nothing timed is left.
    public var untimedOpen: [AgendaItem] { (overdue + anytime).filter(\.isOpenTask) }

    private static func cost(_ entry: DayTimeline.Entry) -> Int {
        if case .now = entry { 0 } else { 1 }
    }

    private static func start(of entry: DayTimeline.Entry) -> Int {
        switch entry {
        case .item(let item): item.startMinute ?? 0
        case .gap(let start, _): start
        case .now(let minute): minute
        }
    }
}

public enum TimelineWidgetData {
    /// Minutes since `day` began (its midnight in `calendar`) at `now`. Past 1440 after midnight when the day runs
    /// late (*Day Ends At*), so everything on it reads as over; negative before it starts.
    public static func minute(of now: Date, on day: LocalDay, calendar: Calendar) -> Int {
        calendar.dateComponents([.minute], from: day.startDate(in: calendar), to: now).minute ?? 0
    }

    /// When the widget should redraw, in minutes since the day's midnight: now, every `step` minutes on the
    /// `step`, and each start and end of a timed item, through `end`.
    public static func refreshMinutes(_ day: AgendaDay, from now: Int, through end: Int, step: Int = 15) -> [Int] {
        guard end > now, step > 0 else { return [now] }
        var minutes: Set<Int> = [now]
        var next = (now / step + 1) * step
        while next <= end {
            minutes.insert(next)
            next += step
        }
        for item in day.timed {
            for minute in [item.startMinute, item.endMinute].compactMap({ $0 }) where minute > now && minute <= end {
                minutes.insert(minute)
            }
        }
        return minutes.sorted()
    }
}
