import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// The agenda (PROJECT.md §5.7, D13): dated tasks and calendar events in List, Day, 3-Day, Week or Month.
///
/// Inputs (tasks in range, events, dismissals) are snapshotted into values and merged off the main actor, so drawing
/// only lays out precomputed days.
struct AgendaView: View {
    @Environment(AppState.self) private var appState
    @Environment(CalendarService.self) private var calendars
    @Environment(SettingsStore.self) private var settings
    private var showDismissed: Bool { settings.settings.showDismissedEvents }
    @State private var anchor: LocalDay?
    @State private var isJumping = false

    private var mode: AgendaMode { appState.agendaMode }
    private var day: LocalDay { anchor ?? appState.today }
    private var days: [LocalDay] {
        AgendaRange.days(for: mode, anchor: day, firstWeekday: appState.calendar.firstWeekday)
    }

    var body: some View {
        @Bindable var appState = appState
        AgendaContent(
            mode: mode, days: days, showDismissed: showDismissed,
            onOpenDay: { tapped in
                anchor = tapped
                appState.agendaMode = .day
            }
        )
        .id(mode)
        .navigationTitle(title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                // A menu where width is tight (iPhone, narrow iPad); five segments otherwise.
                ViewThatFits {
                    Picker("View", selection: $appState.agendaMode) {
                        ForEach(AgendaMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Picker("View", selection: $appState.agendaMode) {
                        ForEach(AgendaMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Previous", systemImage: "chevron.left") { move(-1) }
                Button("Today") { anchor = nil }
                    .disabled(anchor == nil || anchor == appState.today)
                Button("Next", systemImage: "chevron.right") { move(1) }
                Button("Go to Date", systemImage: "calendar") { isJumping = true }
                    .popover(isPresented: $isJumping) { jumpPicker }
            }
            ToolbarItem(placement: .secondaryAction) {
                @Bindable var settings = settings
                Toggle("Show Dismissed Events", isOn: $settings.settings.showDismissedEvents)
            }
        }
        .task { await calendars.requestAccessIfNeeded() }
        #if os(iOS)
            .gesture(
                DragGesture(minimumDistance: 40).onEnded { value in
                    // Horizontal swipes page through periods; the grid's own drags start on task blocks.
                    guard abs(value.translation.width) > 2 * abs(value.translation.height) else { return }
                    move(value.translation.width < 0 ? 1 : -1)
                }, including: .gesture)
        #endif
    }

    private func move(_ direction: Int) {
        withAnimation(.snappy) { anchor = AgendaRange.step(mode, anchor: day, by: direction) }
    }

    private var title: String {
        let calendar = appState.calendar
        let start = days.first?.startDate(in: calendar) ?? .now
        switch mode {
        case .list: return String(localized: "Agenda")
        case .day: return DueText.day(day, today: appState.today, calendar: calendar)
        case .month: return day.startDate(in: calendar).formatted(.dateTime.month(.wide).year())
        case .threeDay, .week:
            let end = days.last?.startDate(in: calendar) ?? start
            return
                "\(start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }

    @State private var jumpMonth = CalendarMonth(containing: LocalDay(year: 2026, month: 1, day: 1)!)

    private var jumpPicker: some View {
        MonthCalendarView(
            selection: day, month: $jumpMonth, today: appState.today, calendar: appState.calendar,
            onSelect: { picked in
                anchor = picked
                isJumping = false
            }
        )
        .padding()
        .frame(width: 300)
        .onAppear { jumpMonth = CalendarMonth(containing: day) }
        .presentationCompactAdaptation(.popover)
    }
}

/// Owns the task query for the visible days and the merged result.
private struct AgendaContent: View {
    let mode: AgendaMode
    let days: [LocalDay]
    let showDismissed: Bool
    let onOpenDay: (LocalDay) -> Void

    @Environment(AppState.self) private var appState
    @Environment(CalendarService.self) private var calendars
    @Environment(SettingsStore.self) private var settings
    @Query private var tasks: [TodoTask]
    @Query private var dismissedRows: [DismissedEvent]
    @State private var merged: [AgendaDay] = []

    init(mode: AgendaMode, days: [LocalDay], showDismissed: Bool, onOpenDay: @escaping (LocalDay) -> Void) {
        self.mode = mode
        self.days = days
        self.showDismissed = showDismissed
        self.onOpenDay = onOpenDay
        let first = days.first ?? LocalDay(year: 2000, month: 1, day: 1)!
        _tasks = Query(TaskQueries.agenda(from: first, to: days.last ?? first))
    }

    /// Everything the merge depends on, as values.
    private struct Inputs: Equatable {
        let days: [LocalDay]
        let tasks: [AgendaTask]
        let dismissed: Set<DismissalKey>
        let showDismissed: Bool
        let revision: Int
        let visible: Set<String>
        let defaultDuration: Int
    }

    private var inputs: Inputs {
        Inputs(
            days: days, tasks: tasks.compactMap(AgendaTask.init),
            dismissed: Set(
                dismissedRows.compactMap { row in
                    LocalDay(row.occurrenceDay).map {
                        DismissalKey(externalID: row.eventExternalID, occurrenceDay: $0)
                    }
                }),
            showDismissed: showDismissed, revision: calendars.revision, visible: calendars.visibleCalendarIDs,
            defaultDuration: settings.settings.defaultDuration)
    }

    var body: some View {
        Group {
            switch mode {
            case .list: AgendaListView(days: merged)
            case .day, .threeDay, .week: TimeGridView(days: merged)
            case .month: MonthAgendaView(days: merged, onOpenDay: onOpenDay)
            }
        }
        .task(id: inputs) {
            let inputs = inputs
            let calendar = appState.calendar
            guard let first = inputs.days.first, let last = inputs.days.last else { return }
            let interval = DateInterval(
                start: first.startDate(in: calendar), end: last.adding(days: 1).startDate(in: calendar))
            let events = await calendars.events(in: interval, calendar: calendar)
            merged = await Task.detached {
                AgendaMerge.days(
                    inputs.days, tasks: inputs.tasks, events: events, dismissed: inputs.dismissed,
                    showDismissed: inputs.showDismissed, defaultDuration: inputs.defaultDuration, calendar: calendar)
            }.value
        }
    }
}
