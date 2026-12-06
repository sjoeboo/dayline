import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// Settings → Calendars (PROJECT.md §5.7): which calendars Dayline shows on this device, grouped by account, plus this
/// week's events as a quick check (and a place to dismiss or restore them).
struct CalendarsSettingsView: View {
    @Environment(CalendarService.self) private var calendars
    @State private var selectedEvent: AgendaEvent?

    var body: some View {
        ThemedForm {
            switch calendars.access {
            case .notDetermined:
                ProgressView()
            case .denied:
                CalendarAccessDeniedView()
            case .granted:
                ForEach(CalendarSelection.grouped(calendars.calendars), id: \.source) { group in
                    Section(group.source) {
                        ForEach(group.calendars) { info in
                            Toggle(isOn: visible(info.id)) {
                                Label {
                                    Text(info.title)
                                } icon: {
                                    Circle().fill(Color(hex: info.colorHex) ?? .gray).frame(width: 12, height: 12)
                                }
                            }
                        }
                    }
                }
                if calendars.calendars.isEmpty {
                    Text("No calendars on this device. Add accounts in the system's Calendar settings.")
                        .foregroundStyle(.secondary)
                }
                WeekEventsSection(selected: $selectedEvent)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Calendars")
        // On the form, not the section: a sheet attached inside a Form section can dismiss the parent sheet.
        .sheet(item: $selectedEvent) { EventDetailView(event: $0) }
        .task { await calendars.requestAccessIfNeeded() }
    }

    private func visible(_ id: String) -> Binding<Bool> {
        Binding(get: { calendars.selection.isVisible(id) }, set: { calendars.setVisible(id, $0) })
    }
}

/// Shown when calendar access was refused or is restricted.
struct CalendarAccessDeniedView: View {
    @Environment(CalendarService.self) private var calendars

    var body: some View {
        ContentUnavailableView {
            Label("No Access to Calendars", systemImage: "calendar.badge.exclamationmark")
        } description: {
            Text("Dayline shows your events next to your tasks. It only reads them and never changes your calendars.")
        } actions: {
            Button("Open Settings") { calendars.openSystemSettings() }
        }
    }
}

/// This week's events from the visible calendars, with their dismissed state (synced through `DismissedEvent`).
private struct WeekEventsSection: View {
    @Environment(CalendarService.self) private var calendars
    @Environment(AppState.self) private var appState
    @Query private var dismissed: [DismissedEvent]
    @Binding var selected: AgendaEvent?
    @State private var events: [AgendaEvent] = []

    private var dismissedKeys: Set<DismissalKey> {
        Set(
            dismissed.compactMap { row in
                LocalDay(row.occurrenceDay).map { DismissalKey(externalID: row.eventExternalID, occurrenceDay: $0) }
            })
    }

    private var week: DateInterval {
        let start = appState.today.startDate(in: appState.calendar)
        return DateInterval(start: start, end: appState.today.adding(days: 7).startDate(in: appState.calendar))
    }

    var body: some View {
        Section {
            if events.isEmpty {
                Text("No events in the next 7 days.").foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                Button {
                    selected = event
                } label: {
                    EventRow(event: event, isDismissed: dismissedKeys.contains(event.id), today: appState.today)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Next 7 Days")
        }
        .task(id: TaskKey(revision: calendars.revision, visible: calendars.visibleCalendarIDs, today: appState.today)) {
            events = await calendars.events(in: week, calendar: appState.calendar)
        }
    }

    private struct TaskKey: Equatable {
        let revision: Int
        let visible: Set<String>
        let today: LocalDay
    }
}

struct EventRow: View {
    let event: AgendaEvent
    let isDismissed: Bool
    let today: LocalDay
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: event.colorHex) ?? .gray)
                .frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).strikethrough(isDismissed)
                Text(EventText.when(event, today: today, calendar: appState.calendar))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isDismissed {
                Image(systemName: "eye.slash").foregroundStyle(.secondary).accessibilityLabel("Dismissed")
            }
        }
        .opacity(isDismissed ? 0.5 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

enum EventText {
    /// "Today, 9:30 AM – 10:00 AM" or "Tue, Dec 8 · All day".
    static func when(_ event: AgendaEvent, today: LocalDay, calendar: Calendar) -> String {
        let day = DueText.day(event.occurrenceDay, today: today, calendar: calendar)
        if event.isAllDay { return String(localized: "\(day) · All day") }
        let style = Date.FormatStyle(calendar: calendar).hour().minute()
        return "\(day), \(event.start.formatted(style)) – \(event.end.formatted(style))"
    }
}
