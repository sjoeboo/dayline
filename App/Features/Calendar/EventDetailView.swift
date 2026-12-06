import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// A calendar event, read-only (D12): when, calendar, location, notes, "Open in Calendar", and Dismiss / Restore,
/// which only hides it inside Dayline.
struct EventDetailView: View {
    let event: AgendaEvent

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(CalendarService.self) private var calendars
    @Environment(\.dismiss) private var close
    @Query private var dismissedRows: [DismissedEvent]

    init(event: AgendaEvent) {
        self.event = event
        let id = event.externalID
        let day = event.occurrenceDay.string
        _dismissedRows = Query(
            filter: #Predicate<DismissedEvent> { $0.eventExternalID == id && $0.occurrenceDay == day })
    }

    private var isDismissed: Bool { !dismissedRows.isEmpty }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    LabeledContent(
                        "When", value: EventText.when(event, today: appState.today, calendar: appState.calendar))
                    LabeledContent("Calendar") {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: event.colorHex) ?? .gray).frame(width: 10, height: 10)
                            Text(event.calendarTitle)
                        }
                    }
                    if let location = event.location {
                        LabeledContent("Location", value: location)
                    }
                    if let url = event.url {
                        Link(url.absoluteString, destination: url).lineLimit(1)
                    }
                }
                if let notes = event.notes {
                    Section("Notes") { Text(notes).textSelection(.enabled) }
                }
                Section {
                    Button("Open in Calendar", systemImage: "calendar") { calendars.openInCalendar(event) }
                    if isDismissed {
                        Button("Show in Dayline Again", systemImage: "eye") { services.undismiss(event) }
                    } else {
                        Button("Dismiss in Dayline", systemImage: "eye.slash") {
                            services.dismiss(event)
                            close()
                        }
                    }
                } footer: {
                    Text(
                        "Dismissing hides this occurrence in Dayline on all your devices. Your calendar isn't changed.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(event.title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { close() } }
            }
        }
        #if os(macOS)
            .frame(width: 400, height: 420)
        #else
            .presentationDetents([.medium, .large]).sheetGrabber()
        #endif
    }
}
