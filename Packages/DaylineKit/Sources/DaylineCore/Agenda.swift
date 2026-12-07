import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

// The agenda (PROJECT.md §5.7, D13): dated tasks and calendar events on one timeline. Everything here is pure value
// logic, so it can run off the main actor and is unit-tested; views only draw the result.

/// The agenda's view modes, in toolbar order (⌘1–⌘5).
public enum AgendaMode: String, CaseIterable, Sendable, Identifiable {
    // New modes go last: the order is the ⌘1… shortcut order.
    case list, day, threeDay, week, month, timeline

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .list: "List"
        case .day: "Day"
        case .threeDay: "3 Days"
        case .week: "Week"
        case .month: "Month"
        case .timeline: "Timeline"
        }
    }

    /// Whether the mode draws a time grid.
    public var isTimeGrid: Bool { self == .day || self == .threeDay || self == .week }
}

/// Which days a mode shows around an anchor day, and how far previous/next moves.
public enum AgendaRange {
    /// The days on screen. List: the anchor and the next `listDays - 1` days (scroll loads more). Week: the week
    /// containing the anchor (by `firstWeekday`). Month: the six-week grid of the anchor's month.
    public static func days(
        for mode: AgendaMode, anchor: LocalDay, firstWeekday: Int, listDays: Int = 30
    ) -> [LocalDay] {
        switch mode {
        case .list: return (0..<max(listDays, 1)).map(anchor.adding(days:))
        case .day, .timeline: return [anchor]
        case .threeDay: return (0..<3).map(anchor.adding(days:))
        case .week:
            let start = anchor.adding(days: -Weekday(anchor).position(inWeekStartingOn: firstWeekday))
            return (0..<7).map(start.adding(days:))
        case .month:
            return CalendarMonth(containing: anchor).weeks(firstWeekday: firstWeekday).flatMap { $0 }
        }
    }

    /// The anchor after one previous (-1) or next (+1) step.
    public static func step(_ mode: AgendaMode, anchor: LocalDay, by direction: Int) -> LocalDay {
        switch mode {
        case .list, .day, .timeline: anchor.adding(days: direction)
        case .threeDay: anchor.adding(days: 3 * direction)
        case .week: anchor.adding(days: 7 * direction)
        case .month: anchor.adding(months: direction)
        }
    }
}

/// A task as the agenda needs it: a value, so merging and layout can run off the main actor.
public struct AgendaTask: Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let dueDay: LocalDay
    public let dueMinute: Int?
    public let durationMinutes: Int?
    public let isCompleted: Bool
    public let priority: Priority
    public let listColorHex: String?
    public let isRepeating: Bool

    public init(
        id: UUID, title: String, dueDay: LocalDay, dueMinute: Int? = nil, durationMinutes: Int? = nil,
        isCompleted: Bool = false, priority: Priority = .none, listColorHex: String? = nil, isRepeating: Bool = false
    ) {
        self.id = id
        self.title = title
        self.dueDay = dueDay
        self.dueMinute = dueMinute
        self.durationMinutes = durationMinutes
        self.isCompleted = isCompleted
        self.priority = priority
        self.listColorHex = listColorHex
        self.isRepeating = isRepeating
    }

    /// nil for an undated task (the agenda leaves those to the Unscheduled drawer).
    public init?(_ task: TodoTask) {
        guard let day = task.dueLocalDay else { return nil }
        self.init(
            id: task.id, title: task.title, dueDay: day, dueMinute: task.dueMinute,
            durationMinutes: task.durationMinutes, isCompleted: task.isCompleted, priority: task.priorityLevel,
            listColorHex: task.list?.colorHex, isRepeating: task.isRepeating)
    }
}

/// One thing on the agenda on one day.
public struct AgendaItem: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case task(AgendaTask)
        case event(AgendaEvent, isDismissed: Bool)
    }

    public let kind: Kind
    public let day: LocalDay
    /// Minutes after midnight on `day`; nil for all-day items.
    public let startMinute: Int?
    /// Clipped to `day` (a multi-day event shows its part on each day).
    public let endMinute: Int?

    public init(kind: Kind, day: LocalDay, startMinute: Int?, endMinute: Int?) {
        self.kind = kind
        self.day = day
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public var id: String {
        switch kind {
        case .task(let task): "task-\(task.id.uuidString)"
        case .event(let event, _): "event-\(event.externalID)-\(event.occurrenceDay.string)-\(day.string)"
        }
    }

    public var isAllDay: Bool { startMinute == nil }

    public var title: String {
        switch kind {
        case .task(let task): task.title
        case .event(let event, _): event.title
        }
    }

    /// A task not yet checked off: it isn't over when its time is, unlike an event.
    public var isOpenTask: Bool {
        if case .task(let task) = kind { !task.isCompleted } else { false }
    }

    /// Whether the item is behind the user at `minute`: an event (or a done task) that has ended. An open task is
    /// never over, however late.
    public func isOver(at minute: Int) -> Bool {
        guard let end = endMinute, end <= minute else { return false }
        return !isOpenTask
    }

    /// An open task whose time has passed.
    public func isLate(at minute: Int) -> Bool {
        guard let end = endMinute, end <= minute else { return false }
        return isOpenTask
    }

    /// For sorting: all-day first, then by start, then title.
    fileprivate var sortKey: (Int, Int, String) { (isAllDay ? 0 : 1, startMinute ?? 0, title) }
}

/// One day of the agenda.
public struct AgendaDay: Hashable, Sendable, Identifiable {
    public let day: LocalDay
    public var allDay: [AgendaItem]
    public var timed: [AgendaItem]

    public init(day: LocalDay, allDay: [AgendaItem], timed: [AgendaItem]) {
        self.day = day
        self.allDay = allDay
        self.timed = timed
    }

    public var id: LocalDay { day }
    public var isEmpty: Bool { allDay.isEmpty && timed.isEmpty }
    public var all: [AgendaItem] { allDay + timed }
}

/// Merges tasks and events into days (§5.7).
public enum AgendaMerge {
    /// - Parameters:
    ///   - days: The days to fill, in order.
    ///   - dismissed: Dismissed event occurrences. Left out unless `showDismissed`, which keeps them (dimmed).
    ///   - defaultDuration: Length of a timed task without a duration (D13, default 30).
    public static func days(
        _ days: [LocalDay], tasks: [AgendaTask], events: [AgendaEvent], dismissed: Set<DismissalKey>,
        showDismissed: Bool, defaultDuration: Int = 30, calendar: Calendar
    ) -> [AgendaDay] {
        var result = days.map { AgendaDay(day: $0, allDay: [], timed: []) }
        let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) })

        for task in tasks {
            guard let slot = index[task.dueDay] else { continue }
            if let start = task.dueMinute {
                let end = min(start + max(task.durationMinutes ?? defaultDuration, 5), TimeOfDay.minutesPerDay)
                result[slot].timed.append(
                    AgendaItem(kind: .task(task), day: task.dueDay, startMinute: start, endMinute: end))
            } else {
                result[slot].allDay.append(
                    AgendaItem(kind: .task(task), day: task.dueDay, startMinute: nil, endMinute: nil))
            }
        }

        for event in events {
            let isDismissed = dismissed.contains(event.id)
            if isDismissed, !showDismissed { continue }
            for (day, range) in spans(of: event, calendar: calendar) {
                guard let slot = index[day] else { continue }
                let kind = AgendaItem.Kind.event(event, isDismissed: isDismissed)
                if let range {
                    result[slot].timed.append(
                        AgendaItem(kind: kind, day: day, startMinute: range.lowerBound, endMinute: range.upperBound))
                } else {
                    result[slot].allDay.append(AgendaItem(kind: kind, day: day, startMinute: nil, endMinute: nil))
                }
            }
        }

        for slot in result.indices {
            result[slot].allDay.sort { $0.sortKey < $1.sortKey }
            result[slot].timed.sort { $0.sortKey < $1.sortKey }
        }
        return result
    }

    /// The days an event touches, with its minutes on each (nil = all day). An all-day event's end is exclusive
    /// (EventKit ends it at the next midnight); a timed event ending exactly at midnight doesn't spill into the next
    /// day.
    static func spans(of event: AgendaEvent, calendar: Calendar) -> [(LocalDay, Range<Int>?)] {
        let first = LocalDay(event.start, calendar: calendar)
        if event.isAllDay {
            var last = LocalDay(event.end, calendar: calendar)
            if last > first, event.end == last.startDate(in: calendar) { last = last.adding(days: -1) }
            return (0...max(first.days(until: last), 0)).map { (first.adding(days: $0), nil) }
        }
        let endInstant = max(event.end, event.start.addingTimeInterval(60))
        var last = LocalDay(endInstant, calendar: calendar)
        if last > first, endInstant == last.startDate(in: calendar) { last = last.adding(days: -1) }
        return (0...first.days(until: last)).map { offset in
            let day = first.adding(days: offset)
            let dayStart = day.startDate(in: calendar)
            let startMinute = max(0, Int(event.start.timeIntervalSince(dayStart) / 60))
            let endMinute = min(
                TimeOfDay.minutesPerDay, Int((endInstant.timeIntervalSince(dayStart) / 60).rounded(.up)))
            return (day, startMinute..<max(endMinute, startMinute + 1))
        }
    }
}

/// Where a timed item sits in a day column: Calendar.app-style column packing.
public struct TimelineFrame: Hashable, Sendable {
    public let id: String
    public let startMinute: Int
    /// At least `minimumMinutes` after `startMinute`, so short items stay tappable.
    public let endMinute: Int
    public let column: Int
    public let columnCount: Int
}

public enum TimelineLayout {
    /// Overlapping items share the width: each cluster of transitively overlapping items is split into as many
    /// columns as it needs at its busiest, and every item takes the first free column. Items are sized to at least
    /// `minimumMinutes` before overlap is computed, so a 5-minute item doesn't hide under its neighbour.
    public static func layout(_ items: [AgendaItem], minimumMinutes: Int = 15) -> [TimelineFrame] {
        let timed = items.compactMap { item -> (id: String, start: Int, end: Int)? in
            guard let start = item.startMinute else { return nil }
            let end = max(item.endMinute ?? start, start + minimumMinutes)
            return (item.id, start, end)
        }
        .sorted { ($0.start, -$0.end, $0.id) < ($1.start, -$1.end, $1.id) }

        var frames: [TimelineFrame] = []
        var cluster: [(id: String, start: Int, end: Int, column: Int)] = []
        var clusterEnd = Int.min

        func flush() {
            let count = (cluster.map(\.column).max() ?? -1) + 1
            frames += cluster.map {
                TimelineFrame(
                    id: $0.id, startMinute: $0.start, endMinute: $0.end, column: $0.column, columnCount: count)
            }
            cluster = []
        }

        for item in timed {
            // A new cluster starts once nothing in the current one is still running.
            if !cluster.isEmpty, item.start >= clusterEnd {
                flush()
                clusterEnd = Int.min
            }
            // First column whose items have all ended by this start.
            var column = 0
            while cluster.contains(where: { $0.column == column && $0.end > item.start }) { column += 1 }
            cluster.append((item.id, item.start, item.end, column))
            clusterEnd = max(clusterEnd, item.end)
        }
        if !cluster.isEmpty { flush() }
        return frames
    }
}

/// Drag and resize arithmetic for the time grid.
public enum AgendaGeometry {
    public static let snapMinutes = 15

    /// The minute at a vertical offset in a day column, snapped and clamped to the day.
    public static func minute(atY y: Double, hourHeight: Double, snap: Int = snapMinutes) -> Int {
        let raw = Int((y / hourHeight * 60).rounded())
        return clampStart(snapped(raw, to: snap))
    }

    public static func snapped(_ minute: Int, to snap: Int = snapMinutes) -> Int {
        guard snap > 1 else { return minute }
        return Int((Double(minute) / Double(snap)).rounded()) * snap
    }

    /// A start that leaves room for at least one snap step before midnight.
    public static func clampStart(_ minute: Int) -> Int {
        min(max(minute, 0), TimeOfDay.minutesPerDay - snapMinutes)
    }

    /// Minutes for a drag on a view that isn't drawn to scale (the Timeline): one snap step per `pointsPerStep`.
    public static func steppedMinutes(forDrag points: Double, pointsPerStep: Double = 22) -> Int {
        guard pointsPerStep > 0 else { return 0 }
        return Int((points / pointsPerStep).rounded()) * snapMinutes
    }

    /// A task moved by a drag: new start (snapped, kept within the day), same duration.
    public static func moved(start: Int, byMinutes delta: Int) -> Int {
        clampStart(snapped(start + delta))
    }

    /// A duration after dragging the bottom edge: snapped, at least one step, not past midnight.
    public static func resized(start: Int, duration: Int, byMinutes delta: Int) -> Int {
        let end = min(snapped(start + duration + delta), TimeOfDay.minutesPerDay)
        return max(end - start, snapMinutes)
    }
}

extension TaskQueries {
    /// Tasks (open and completed) due in `[from, to]`, for the agenda.
    public static func agenda(from: LocalDay, to: LocalDay) -> FetchDescriptor<TodoTask> {
        let start = from.string
        let end = to.string
        return FetchDescriptor(
            predicate: #Predicate { task in
                task.dueDay != nil && (task.dueDay ?? "") >= start && (task.dueDay ?? "") <= end
            },
            sortBy: dueOrder)
    }
}

extension TaskRepository {
    /// Moves a task to a day and time from the agenda (drag, resize, drop). A nil `time` makes it all-day.
    public func place(_ task: TodoTask, on day: LocalDay, at time: TimeOfDay?, durationMinutes: Int?) throws {
        try update(task) { task in
            task.dueLocalDay = day
            task.dueTime = time
            task.durationMinutes = time == nil ? nil : durationMinutes
        }
    }
}
