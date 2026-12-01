import DaylineCore
import DaylineModels
import EventKit
import Foundation
import Observation
import SwiftUI

#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

/// Read-only access to the user's calendars (PROJECT.md D12, D18). Google and Exchange appear here when they're added
/// to the system's Calendar accounts. Access is requested the first time Agenda or Settings → Calendars opens.
@MainActor
@Observable
final class CalendarService {
    enum Access: Equatable { case notDetermined, granted, denied }

    private(set) var access: Access
    private(set) var calendars: [CalendarInfo] = []
    private(set) var selection: CalendarSelection
    /// Bumped when the event store changes, so views re-fetch.
    private(set) var revision = 0

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private let source: StoreEventSource
    @ObservationIgnored private var cache: [CacheKey: [AgendaEvent]] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?

    private struct CacheKey: Hashable {
        let interval: DateInterval
        let visible: Set<String>
    }

    init() {
        source = StoreEventSource(store: store)
        selection = CalendarSelection(store: DefaultsKeyValueStore.standard)
        access = Self.currentAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.storeChanged() }
        }
        if access == .granted { reloadCalendars() }
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied  // denied, restricted, or write-only (which can't read)
        }
    }

    /// Asks for full (read) access the first time; later calls just refresh the state.
    func requestAccessIfNeeded() async {
        if access == .notDetermined {
            _ = try? await store.requestFullAccessToEvents()
        }
        access = Self.currentAccess()
        if access == .granted { reloadCalendars() }
    }

    var visibleCalendarIDs: Set<String> { selection.visible(among: calendars) }

    func setVisible(_ id: String, _ visible: Bool) {
        selection.setVisible(id, visible)
        selection.save(to: DefaultsKeyValueStore.standard)
    }

    /// Events in `interval` from the visible calendars. Fetched off the main actor; cached per range and selection
    /// until the store changes.
    func events(in interval: DateInterval, calendar: Calendar) async -> [AgendaEvent] {
        guard access == .granted else { return [] }
        let key = CacheKey(interval: interval, visible: visibleCalendarIDs)
        if let cached = cache[key] { return cached }
        let source = source
        let events = await Task.detached {
            source.agendaEvents(in: interval, visible: key.visible, calendar: calendar)
        }.value
        cache[key] = events
        return events
    }

    private func storeChanged() {
        cache = [:]
        reloadCalendars()
        revision += 1
    }

    private func reloadCalendars() {
        calendars = source.calendars()
    }

    /// Opens the event's day in Calendar (read-only hand-off).
    func openInCalendar(_ event: AgendaEvent) {
        let interval = Int(event.start.timeIntervalSinceReferenceDate)
        #if canImport(UIKit)
            if let url = URL(string: "calshow:\(interval)") { UIApplication.shared.open(url) }
        #else
            if let url = URL(string: "ical://") { NSWorkspace.shared.open(url) }
        #endif
    }

    /// Opens the system's privacy settings for calendars (after a denial).
    func openSystemSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #else
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
        #endif
    }
}

/// `EKEventStore` as an `EventSource`. Only reads: calendars and `events(matching:)`.
private struct StoreEventSource: EventSource, @unchecked Sendable {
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

/// `UserDefaults.standard` as a `KeyValueStoring`, for device-local preferences.
final class DefaultsKeyValueStore: KeyValueStoring, @unchecked Sendable {
    static let standard = DefaultsKeyValueStore()
    func object(forKey key: String) -> Any? { UserDefaults.standard.object(forKey: key) }
    func set(_ value: Any?, forKey key: String) { UserDefaults.standard.set(value, forKey: key) }
}
