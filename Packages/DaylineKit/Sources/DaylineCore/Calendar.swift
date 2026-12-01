import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

// Calendar integration (PROJECT.md D12, §5.7): read-only EventKit, abstracted so the logic here is tested without
// permissions. The app adapts `EKEventStore` to `EventSource`; nothing in Dayline ever writes to a calendar.

/// One calendar as the app sees it.
public struct CalendarInfo: Hashable, Sendable, Identifiable {
    /// `EKCalendar.calendarIdentifier` (device-local, which is fine: the selection is device-local too).
    public let id: String
    public let title: String
    public let colorHex: String?
    /// `EKSource.title`, e.g. "iCloud", "Google", "On My Mac".
    public let sourceTitle: String

    public init(id: String, title: String, colorHex: String?, sourceTitle: String) {
        self.id = id
        self.title = title
        self.colorHex = colorHex
        self.sourceTitle = sourceTitle
    }
}

/// A raw event from the store, before Dayline's mapping.
public struct EventRecord: Hashable, Sendable {
    /// `calendarItemExternalIdentifier`: the server's ID, the same on every device. All occurrences of a repeating
    /// event share it.
    public let externalID: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let calendarID: String
    public let location: String?
    public let notes: String?
    public let url: URL?

    public init(
        externalID: String, title: String, start: Date, end: Date, isAllDay: Bool, calendarID: String,
        location: String? = nil, notes: String? = nil, url: URL? = nil
    ) {
        self.externalID = externalID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.location = location
        self.notes = notes
        self.url = url
    }
}

/// An event in Dayline's agenda.
public struct AgendaEvent: Hashable, Sendable, Identifiable {
    public let externalID: String
    /// The day this occurrence starts on (in the calendar's time zone). With `externalID` it identifies one
    /// occurrence of a repeating event across devices.
    public let occurrenceDay: LocalDay
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let colorHex: String?
    public let calendarID: String
    public let calendarTitle: String
    public let location: String?
    public let notes: String?
    public let url: URL?

    public var id: DismissalKey { DismissalKey(externalID: externalID, occurrenceDay: occurrenceDay) }

    /// Maps a store record, taking color and title from its calendar. An untitled event reads "New Event", as in
    /// Calendar.
    public init(_ record: EventRecord, calendar info: CalendarInfo?, calendar: Calendar) {
        externalID = record.externalID
        occurrenceDay = LocalDay(record.start, calendar: calendar)
        let trimmed = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        title = trimmed.isEmpty ? String(localized: "New Event") : trimmed
        start = record.start
        end = max(record.end, record.start)
        isAllDay = record.isAllDay
        colorHex = info?.colorHex
        calendarID = record.calendarID
        calendarTitle = info?.title ?? ""
        location = record.location.flatMap { $0.isEmpty ? nil : $0 }
        notes = record.notes.flatMap { $0.isEmpty ? nil : $0 }
        url = record.url
    }
}

/// Read access to a calendar store. `EKEventStore` in the app, a fake in tests.
public protocol EventSource: Sendable {
    func calendars() -> [CalendarInfo]
    func events(in interval: DateInterval, calendarIDs: Set<String>) -> [EventRecord]
}

extension EventSource {
    /// Agenda events from the visible calendars, sorted all-day first, then by start and title.
    public func agendaEvents(in interval: DateInterval, visible: Set<String>, calendar: Calendar) -> [AgendaEvent] {
        let infos = Dictionary(calendars().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return events(in: interval, calendarIDs: visible)
            .map { AgendaEvent($0, calendar: infos[$0.calendarID], calendar: calendar) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                return (lhs.start, lhs.title) < (rhs.start, rhs.title)
            }
    }
}

// MARK: - Selection

/// Which calendars this device shows (§5.7: per device). Stores the *hidden* identifiers, so a calendar added later is
/// visible by default.
public struct CalendarSelection: Equatable, Sendable {
    public private(set) var hidden: Set<String>

    public init(hidden: Set<String> = []) { self.hidden = hidden }

    public func isVisible(_ id: String) -> Bool { !hidden.contains(id) }

    public mutating func setVisible(_ id: String, _ visible: Bool) {
        if visible { hidden.remove(id) } else { hidden.insert(id) }
    }

    public func visible(among calendars: [CalendarInfo]) -> Set<String> {
        Set(calendars.map(\.id).filter(isVisible))
    }

    /// Calendars grouped by source, sources and calendars by title.
    public static func grouped(_ calendars: [CalendarInfo]) -> [(source: String, calendars: [CalendarInfo])] {
        Dictionary(grouping: calendars, by: \.sourceTitle)
            .map { ($0.key, $0.value.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    // Stored as an array of identifiers under `SettingsKey.hiddenCalendarIDs` (device-local).

    public init(store: KeyValueStoring) {
        hidden = Set(store.object(forKey: SettingsKey.hiddenCalendarIDs) as? [String] ?? [])
    }

    public func save(to store: KeyValueStoring) {
        store.set(hidden.sorted(), forKey: SettingsKey.hiddenCalendarIDs)
    }
}

// MARK: - Dismissal

/// Identifies one occurrence of an event on every device (D12).
///
/// Not `eventIdentifier`: it differs between devices for the same event, and every occurrence of a repeating event
/// shares it. `calendarItemExternalIdentifier` is the server's ID (stable across devices), and the occurrence's day
/// tells the instances of a repeating event apart.
public struct DismissalKey: Hashable, Sendable {
    public let externalID: String
    public let occurrenceDay: LocalDay

    public init(externalID: String, occurrenceDay: LocalDay) {
        self.externalID = externalID
        self.occurrenceDay = occurrenceDay
    }
}

/// Dismissing an event hides it inside Dayline only; the calendar is never touched (D12). Rows are `DismissedEvent`
/// (synced); `DedupeService` merges duplicates created offline on two devices.
@MainActor
public struct DismissService {
    public let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date) {
        self.context = context
        self.now = now
    }

    /// The dismissed occurrences, for fast lookups while drawing the agenda.
    public func dismissedKeys() throws -> Set<DismissalKey> {
        Set(
            try context.fetch(FetchDescriptor<DismissedEvent>()).compactMap { row in
                LocalDay(row.occurrenceDay).map { DismissalKey(externalID: row.eventExternalID, occurrenceDay: $0) }
            })
    }

    public func isDismissed(_ key: DismissalKey) throws -> Bool {
        try !rows(for: key).isEmpty
    }

    public func dismiss(_ key: DismissalKey) throws {
        guard try rows(for: key).isEmpty else { return }
        context.insert(
            DismissedEvent(eventExternalID: key.externalID, occurrenceDay: key.occurrenceDay.string, dismissedAt: now())
        )
        try context.save()
    }

    public func undismiss(_ key: DismissalKey) throws {
        let rows = try rows(for: key)
        guard !rows.isEmpty else { return }
        for row in rows { context.delete(row) }
        try context.save()
    }

    private func rows(for key: DismissalKey) throws -> [DismissedEvent] {
        let id = key.externalID
        let day = key.occurrenceDay.string
        return try context.fetch(
            FetchDescriptor<DismissedEvent>(
                predicate: #Predicate { $0.eventExternalID == id && $0.occurrenceDay == day }))
    }
}
