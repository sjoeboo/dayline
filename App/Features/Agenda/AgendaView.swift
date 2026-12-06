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
    /// Horizontal offset of the visible range while it follows a swipe or slides to the next one.
    @State private var pageOffset: CGFloat = 0
    @State private var pageWidth: CGFloat = 400
    /// Set once a drag is clearly horizontal, so vertical scrolling isn't hijacked.
    @State private var isPaging = false
    @State private var isTrayExpanded = false
    /// The day a running page animation will land on; further taps retarget it instead of stacking animations.
    @State private var pendingDay: LocalDay?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        /// iPhone (and narrow iPad windows): the view switcher is the title menu and paging is in the bottom bar.
        private var isCompact: Bool { horizontalSizeClass == .compact }
    #else
        private let isCompact = false
    #endif

    private var mode: AgendaMode { appState.agendaMode }
    private var day: LocalDay { anchor ?? appState.today }
    private var days: [LocalDay] {
        AgendaRange.days(for: mode, anchor: day, firstWeekday: appState.calendar.firstWeekday)
    }

    var body: some View {
        @Bindable var appState = appState
        Group {
            AgendaContent(
                mode: mode, days: days, showDismissed: showDismissed,
                onOpenDay: { tapped in
                    anchor = tapped
                    appState.agendaMode = .day
                }
            )
            .id(mode)
            .transition(.opacity)
        }
        // Switching views crossfades instead of jumping.
        .animation(.easeInOut(duration: 0.2), value: mode)
        .offset(x: pageOffset)
        .opacity(1 - 0.35 * min(abs(pageOffset) / pageWidth, 1))
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            pageWidth = max($0, 1)
        }
        .clipped()
        // While the tray is open, holding a dragged task at either edge changes weeks (or days/months).
        .overlay {
            if isTrayExpanded, mode != .list {
                HStack {
                    AgendaEdgePocket(forward: false) { move(-1) }
                    Spacer()
                    AgendaEdgePocket(forward: true) { move(1) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if mode != .list { UnscheduledTray(isExpanded: $isTrayExpanded) }
        }
        // Outside `.clipped()`, so the canvas reaches under the bars; it stays put while the range pages.
        .themedCanvas()
        .navigationTitle(title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
                if isCompact { compactToolbar } else { regularToolbar }
            #else
                regularToolbar
            #endif
        }
        #if os(iOS)
            // iPhone and iPad: views live in the title menu ("Nov 29 – Dec 5 ⌄").
            .toolbarTitleMenu {
                modePicker.pickerStyle(.inline)
                dismissedToggle
            }
        #endif
        .task { await calendars.requestAccessIfNeeded() }
        #if os(iOS)
            // The range follows the finger and then slides on or springs back. Task blocks' own drags win, since
            // they're child gestures.
            .gesture(pagingGesture, including: .gesture)
        #endif
    }

    private var modePicker: some View {
        @Bindable var appState = appState
        return Picker("View", selection: $appState.agendaMode) {
            ForEach(AgendaMode.allCases) { mode in
                Label(mode.title, systemImage: mode.symbolName).tag(mode)
            }
        }
    }

    private var dismissedToggle: some View {
        @Bindable var settings = settings
        return Toggle("Show Dismissed Events", isOn: $settings.settings.showDismissedEvents)
    }

    /// Mac: a View menu (showing the current view) plus paging, all on the trailing side. iPad: paging only. Not a segmented
    /// control in the middle: that slot is the first thing macOS drops when the window narrows, and then there was
    /// no way to switch views. Trailing items fold into the » overflow menu instead.
    @ToolbarContentBuilder
    private var regularToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            #if os(macOS)
                // iPad uses the title menu: its toolbar drops the title here, and the bare icon looked like a
                // second Go to Date button.
                Menu {
                    modePicker.pickerStyle(.inline)
                    Divider()
                    dismissedToggle
                } label: {
                    Label(mode.title, systemImage: mode.symbolName).labelStyle(.titleAndIcon)
                }
                .help("Change view (⌘1–⌘6)")
            #endif
            Button("Previous", systemImage: "chevron.left") { move(-1) }
            todayButton
            Button("Next", systemImage: "chevron.right") { move(1) }
            jumpButton
        }
    }

    #if os(iOS)
        /// iPhone: views in the title menu, "Go to Date" top right, ‹ Today › in the bottom bar.
        @ToolbarContentBuilder
        private var compactToolbar: some ToolbarContent {
            ToolbarItem(placement: .topBarTrailing) { jumpButton }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Previous", systemImage: "chevron.left") { move(-1) }
                Spacer()
                todayButton
                Spacer()
                Button("Next", systemImage: "chevron.right") { move(1) }
            }
        }
    #endif

    private var todayButton: some View {
        Button("Today") { page(to: nil) }
            .disabled(anchor == nil || anchor == appState.today)
    }

    private var jumpButton: some View {
        Button("Go to Date", systemImage: "calendar") { isJumping = true }
            .popover(isPresented: $isJumping) { jumpPicker }
    }

    private func move(_ direction: Int) {
        page(to: AgendaRange.step(mode, anchor: pendingDay ?? day, by: direction))
    }

    #if os(iOS)
        private var pagingGesture: some Gesture {
            DragGesture(minimumDistance: 15)
                .onChanged { value in
                    let width = value.translation.width
                    if !isPaging {
                        guard abs(width) > 1.5 * abs(value.translation.height), abs(width) > 15 else { return }
                        isPaging = true
                    }
                    pageOffset = width
                }
                .onEnded { value in
                    guard isPaging else { return }
                    isPaging = false
                    let predicted = value.predictedEndTranslation.width
                    if abs(predicted) > pageWidth / 3 || abs(value.translation.width) > pageWidth / 4 {
                        move(predicted < 0 ? 1 : -1)
                    } else {
                        withAnimation(.snappy(duration: 0.25)) { pageOffset = 0 }
                    }
                }
        }
    #endif

    /// Slides the current range off toward the direction of travel and the new one in from the other side. Reduce
    /// Motion: a short crossfade instead.
    private func page(to newAnchor: LocalDay?) {
        let target = newAnchor ?? appState.today
        guard target != day || pageOffset != 0 else { return }
        let forward = target > day || (target == day && pageOffset < 0)
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: 0.15)) {
                anchor = newAnchor
                pageOffset = 0
            }
            return
        }
        if pendingDay != nil {
            pendingDay = target
            return
        }
        pendingDay = target
        let out = forward ? -pageWidth : pageWidth
        withAnimation(.easeIn(duration: 0.14)) {
            pageOffset = out
        } completion: {
            let landing = pendingDay ?? target
            pendingDay = nil
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                anchor = landing == appState.today && newAnchor == nil ? nil : landing
                pageOffset = -out
            }
            withAnimation(.snappy(duration: 0.3)) { pageOffset = 0 }
        }
    }

    private var title: String {
        let calendar = appState.calendar
        let start = days.first?.startDate(in: calendar) ?? .now
        switch mode {
        case .list: return String(localized: "Agenda")
        case .day, .timeline: return DueText.day(day, today: appState.today, calendar: calendar)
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
            case .timeline: TimelineDayView(day: merged.first)
            }
        }
        .task(id: inputs) {
            let inputs = inputs
            let calendar = appState.calendar
            guard let first = inputs.days.first, let last = inputs.days.last else { return }
            let interval = DateInterval(
                start: first.startDate(in: calendar), end: last.adding(days: 1).startDate(in: calendar))
            let events = await calendars.events(in: interval, calendar: calendar)
            guard !Task.isCancelled else { return }
            let result = await Task.detached {
                AgendaMerge.days(
                    inputs.days, tasks: inputs.tasks, events: events, dismissed: inputs.dismissed,
                    showDismissed: inputs.showDismissed, defaultDuration: inputs.defaultDuration, calendar: calendar)
            }.value
            // A newer range may have started while this one merged; don't overwrite it.
            guard !Task.isCancelled else { return }
            merged = result
        }
    }
}
