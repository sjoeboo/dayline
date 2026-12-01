import Foundation

/// One day as a single vertical timeline (Agenda → Timeline): all-day events on top, then timed items in order with
/// the free time between them, a "now" marker on today, and dated tasks without a time under "Anytime". Pure; built
/// from a merged `AgendaDay`.
public struct DayTimeline: Equatable, Sendable {
    public enum Entry: Equatable, Sendable, Identifiable {
        case item(AgendaItem)
        /// Free time from `start` to `end` (minutes after midnight).
        case gap(start: Int, end: Int)
        case now(minute: Int)

        public var id: String {
            switch self {
            case .item(let item): "item-\(item.id)"
            case .gap(let start, let end): "gap-\(start)-\(end)"
            case .now: "now"
            }
        }
    }

    /// All-day calendar events.
    public var allDay: [AgendaItem]
    /// Timed items, gaps and the now marker, in time order.
    public var entries: [Entry]
    /// Dated tasks without a time.
    public var anytime: [AgendaItem]

    /// - Parameters:
    ///   - nowMinute: minutes after midnight when `day` is today, else nil (no marker).
    ///   - minimumGap: shorter free stretches aren't shown.
    public init(_ day: AgendaDay, nowMinute: Int? = nil, minimumGap: Int = 15) {
        allDay = day.allDay.filter { if case .event = $0.kind { true } else { false } }
        anytime = day.allDay.filter { if case .task = $0.kind { true } else { false } }

        let timed = day.timed.sorted {
            ($0.startMinute ?? 0, $0.endMinute ?? 0, $0.id) < ($1.startMinute ?? 0, $1.endMinute ?? 0, $1.id)
        }
        var entries: [Entry] = []
        var nowPlaced = nowMinute == nil
        // Where the timeline is "busy until": overlapping items don't create negative gaps.
        var busyUntil: Int?

        func addGap(from start: Int, to end: Int) {
            guard end > start else { return }
            if !nowPlaced, let now = nowMinute, now >= start, now < end {
                if now - start >= minimumGap { entries.append(.gap(start: start, end: now)) }
                entries.append(.now(minute: now))
                nowPlaced = true
                if end - now >= minimumGap { entries.append(.gap(start: now, end: end)) }
            } else if end - start >= minimumGap {
                entries.append(.gap(start: start, end: end))
            }
        }

        for item in timed {
            let start = item.startMinute ?? 0
            let end = max(item.endMinute ?? start, start)
            if let busy = busyUntil { addGap(from: busy, to: start) }
            // Now is before this item (and not inside a gap already handled): mark it here.
            if !nowPlaced, let now = nowMinute, now < start {
                entries.append(.now(minute: now))
                nowPlaced = true
                // Before the first item: show the time left until it (not the empty morning before now).
                if busyUntil == nil, start - now >= minimumGap { entries.append(.gap(start: now, end: start)) }
            }
            entries.append(.item(item))
            busyUntil = max(busyUntil ?? end, end)
        }
        if !nowPlaced, let now = nowMinute {
            entries.append(.now(minute: now))
        }
        self.entries = entries
    }

    /// "1h 30m", "45m", "2h".
    public static func durationText(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest)m"
        case (_, 0): return "\(hours)h"
        default: return "\(hours)h \(rest)m"
        }
    }
}
