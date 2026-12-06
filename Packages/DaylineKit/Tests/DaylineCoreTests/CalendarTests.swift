import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// A fixed calendar store standing in for EventKit.
struct FakeEventSource: EventSource {
    var infos: [CalendarInfo]
    var records: [EventRecord]
    func calendars() -> [CalendarInfo] { infos }
    func events(in interval: DateInterval, calendarIDs: Set<String>) -> [EventRecord] {
        records.filter { calendarIDs.contains($0.calendarID) && $0.end >= interval.start && $0.start < interval.end }
    }
}

@MainActor
struct CalendarTests {
    let ny = calendar("America/New_York")
    let work = CalendarInfo(id: "w", title: "Work", colorHex: "#FF0000", sourceTitle: "Google")
    let home = CalendarInfo(id: "h", title: "Home", colorHex: nil, sourceTitle: "iCloud")
    let birthdays = CalendarInfo(id: "b", title: "Birthdays", colorHex: "#00FF00", sourceTitle: "Other")

    var week: DateInterval { DateInterval(start: instant("2026-11-30T00:00:00-05:00"), duration: 7 * 86400) }

    func record(
        _ id: String, _ title: String, _ start: String, minutes: Double = 60, allDay: Bool = false, cal: String = "w"
    ) -> EventRecord {
        let begin = instant(start)
        return EventRecord(
            externalID: id, title: title, start: begin, end: begin.addingTimeInterval(minutes * 60), isAllDay: allDay,
            calendarID: cal, location: "", notes: nil)
    }

    @Test func mapsRecordsAndSortsAllDayFirst() {
        let source = FakeEventSource(
            infos: [work, home],
            records: [
                record("2", "Standup", "2026-12-01T09:30:00-05:00", minutes: 15),
                record("1", "  ", "2026-12-01T08:00:00-05:00", cal: "h"),
                record("3", "Holiday", "2026-12-01T00:00:00-05:00", minutes: 1440, allDay: true, cal: "h"),
                // Late evening in New York is already the next day in UTC; the occurrence day is New York's.
                record("4", "Dinner", "2026-12-01T22:00:00-05:00"),
            ])
        let events = source.agendaEvents(in: week, visible: ["w", "h"], calendar: ny)
        #expect(events.map(\.title) == ["Holiday", "New Event", "Standup", "Dinner"])
        #expect(events.map(\.occurrenceDay.string) == Array(repeating: "2026-12-01", count: 4))
        #expect(events[2].colorHex == "#FF0000")
        #expect(events[2].calendarTitle == "Work")
        #expect(events[1].location == nil, "empty strings become nil")
    }

    @Test func hiddenCalendarsAreLeftOut() {
        let source = FakeEventSource(
            infos: [work, home],
            records: [
                record("1", "A", "2026-12-01T09:00:00-05:00", cal: "w"),
                record("2", "B", "2026-12-01T10:00:00-05:00", cal: "h"),
            ])
        var selection = CalendarSelection()
        selection.setVisible("w", false)
        let visible = selection.visible(among: source.calendars())
        #expect(source.agendaEvents(in: week, visible: visible, calendar: ny).map(\.title) == ["B"])
    }

    @Test func selectionPersistsHiddenIDsSoNewCalendarsShow() {
        let store = InMemoryKeyValueStore()
        var selection = CalendarSelection(store: store)
        #expect(selection.isVisible("anything"), "everything is visible by default")
        selection.setVisible("w", false)
        selection.setVisible("h", false)
        selection.setVisible("h", true)
        selection.save(to: store)
        let reloaded = CalendarSelection(store: store)
        #expect(reloaded.hidden == ["w"])
        #expect(reloaded.visible(among: [work, home, birthdays]) == ["h", "b"])
        #expect(store.object(forKey: SettingsKey.hiddenCalendarIDs) as? [String] == ["w"])
        #expect(!SyncedSettingsStore.syncedKeys.contains(SettingsKey.hiddenCalendarIDs), "per device")
    }

    @Test func groupsBySource() {
        let grouped = CalendarSelection.grouped([work, home, birthdays])
        #expect(grouped.map(\.source) == ["Google", "iCloud", "Other"])
    }

    @Test func dismissingOneOccurrenceOfARepeatingEvent() throws {
        let f = try Fixture()
        let service = DismissService(context: f.context, now: { f.clock.now })
        // A weekly event: every occurrence shares the external ID.
        let source = FakeEventSource(
            infos: [work],
            records: [
                record("weekly", "1:1", "2026-12-01T10:00:00-05:00"),
                record("weekly", "1:1", "2026-12-08T10:00:00-05:00"),
            ])
        let fortnight = DateInterval(start: week.start, duration: 14 * 86400)
        let events = source.agendaEvents(in: fortnight, visible: ["w"], calendar: ny)
        try service.dismiss(events[0].id)
        try service.dismiss(events[0].id)  // idempotent

        #expect(try service.isDismissed(events[0].id))
        #expect(try !service.isDismissed(events[1].id), "the next week's occurrence stays")
        #expect(try f.count(DismissedEvent.self) == 1)
        #expect(try service.dismissedKeys() == [events[0].id])

        try service.undismiss(events[0].id)
        #expect(try service.dismissedKeys().isEmpty)
    }

    @Test func dismissalsMatchAcrossDevicesByExternalIDAndDay() throws {
        let f = try Fixture()
        // As synced from another device: only the external ID and the day are stored.
        f.context.insert(DismissedEvent(eventExternalID: "abc", occurrenceDay: "2026-12-01", dismissedAt: .now))
        try f.context.save()
        let here = AgendaEvent(
            record("abc", "Review", "2026-12-01T15:00:00-05:00"), calendar: work, calendar: ny)
        #expect(try DismissService(context: f.context, now: Date.init).isDismissed(here.id))
    }
}

/// D12: Dayline never writes to the user's calendars. Scans the app's sources for EventKit write APIs.
struct EventKitReadOnlyTests {
    static let forbidden = [
        "requestWriteOnlyAccessToEvents", "requestFullAccessToReminders", ".save(_ event", "save(event",
        "saveCalendar", "removeCalendar", ".remove(event", "remove(_ event", ".commit()", "EKEvent(eventStore",
        "EKCalendar(for:", "EKReminder",
    ]

    @Test func appNeverCallsEventKitWriteAPIs() throws {
        let packageRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let repoRoot = packageRoot.deletingLastPathComponent().deletingLastPathComponent()
        var offenders: [String] = []
        for folder in ["App", "Shared", "Widgets", "Packages/DaylineKit/Sources"] {
            let url = repoRoot.appending(path: folder)
            guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                let text = try String(contentsOf: file, encoding: .utf8)
                guard text.contains("EventKit") else { continue }
                for pattern in Self.forbidden where text.contains(pattern) {
                    offenders.append("\(file.lastPathComponent): \(pattern)")
                }
            }
        }
        #expect(offenders.isEmpty, "EventKit write APIs: \(offenders)")
    }
}
