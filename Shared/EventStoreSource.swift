import DaylineCore
import EventKit
import Foundation

// Read-only calendar access shared by the app (`CalendarService`) and the Timeline widget (PROJECT.md D12, D49).
// Nothing in Dayline ever writes to a calendar.

/// `EKEventStore` as an `EventSource`. Only reads: calendars and `events(matching:)`.
struct StoreEventSource: EventSource, @unchecked Sendable {
    // EKEventStore is thread-safe for reads; it's only used here to fetch.
    let store: EKEventStore

    func calendars() -> [CalendarInfo] {
        store.calendars(for: .event).map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier, title: calendar.title, colorHex: Self.hex(calendar.cgColor),
                sourceTitle: calendar.source?.title ?? String(localized: "Other"))
        }
    }

    func events(in interval: DateInterval, calendarIDs: Set<String>) -> [EventRecord] {
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars)
        return store.events(matching: predicate).map { event in
            EventRecord(
                externalID: event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? UUID().uuidString,
                title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                calendarID: event.calendar.calendarIdentifier, location: event.location, notes: event.notes,
                url: event.url)
        }
    }

    private static func hex(_ color: CGColor?) -> String? {
        guard let color,
            let srgb = color.converted(
                to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
            let parts = srgb.components, parts.count >= 3
        else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(parts[0]), byte(parts[1]), byte(parts[2]))
    }
}

/// A `UserDefaults` as a `KeyValueStoring`: the app's own (device-local preferences) or the app group's.
final class DefaultsKeyValueStore: KeyValueStoring, @unchecked Sendable {
    static let standard = DefaultsKeyValueStore(.standard)
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    func object(forKey key: String) -> Any? { defaults.object(forKey: key) }
    func set(_ value: Any?, forKey key: String) { defaults.set(value, forKey: key) }
}

/// The Timeline widget's kind, for reloads from the app.
enum TimelineWidgetKind {
    static let kind = "TimelineWidget"
}
