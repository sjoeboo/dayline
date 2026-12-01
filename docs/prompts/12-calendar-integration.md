# 12 — Calendar integration (EventKit, read-only)

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` D12, D18, §5.7.

## Goal
Read events from the user's Apple calendars (which include Google/Exchange accounts added in system settings), choose which calendars to show, and support "dismiss in Dayline".

## Do
1. `CalendarService` (`@MainActor @Observable`), wrapping `EKEventStore`:
   - Request **full access to events** (`requestFullAccessToEvents`) only when the user opens Agenda or Settings → Calendars for the first time. Add the `NSCalendarsFullAccessUsageDescription` string.
   - Handle denied/restricted with a `ContentUnavailableView` and a button to open System Settings.
   - `calendars` grouped by `EKSource` (title, type) with `cgColor`.
   - `events(in: DateInterval, calendars:) async -> [AgendaEvent]` (value type: externalID = `calendarItemExternalIdentifier`, occurrenceDay, title, start, end, isAllDay, color, location, calendarTitle). Fetch off the main actor; cache per visible range.
   - Observe `EKEventStoreChanged` → invalidate cache.
2. Calendar selection: device-local set of `calendarIdentifier`s (UserDefaults). Default = all calendars visible. Settings → Calendars screen with grouped toggles and color swatches (UI here, linked from Settings later).
3. Dismiss: `DismissService` writes/deletes `DismissedEvent` (SwiftData, synced). Matching uses (externalID, occurrenceDay) because `eventIdentifier` differs across devices and recurring instances share IDs. Explain this in code comments.
4. Event detail popover/sheet (read-only): time, calendar, location, notes, "Open in Calendar" (`calshow:` on iOS, `ical://` / NSWorkspace on macOS), Dismiss/Undismiss.
5. Tests: `AgendaEvent` mapping, dismissal matching for recurring events, selection persistence. Use a protocol over EKEventStore so tests run without permissions.

## Acceptance
- On a Mac with calendars, toggling a calendar updates a debug list of this week's events. Dismissing an event on Mac shows it dismissed on iPhone after sync.
- Never calls any EventKit write API (grep check in tests or a lint script).
