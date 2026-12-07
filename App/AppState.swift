import DaylineCore
import DaylineParsing
import DaylineRecurrence
import Foundation
import Observation

#if canImport(UIKit)
    import UIKit
#endif

/// App-wide UI state: what's selected, the search text, and the logical "today".
///
/// `today` is recomputed at the rollover hour (PROJECT.md D11) and whenever the clock, time zone or calendar day
/// changes, so smart lists move on by themselves.
@MainActor
@Observable
final class AppState {
    var selection: SidebarSelection? = AppState.storedSettings.launchView.selection
    /// Selected task rows. Several on Mac and iPad (and in edit mode on iPhone).
    var selectedTaskIDs: Set<UUID> = []
    /// Set to the task whose title the detail view should focus (Return on a row, new tasks).
    var titleFocusRequest: UUID?

    /// Opens a task from outside its list (a notification, a widget or Spotlight link): shows `selection` and selects
    /// the task there. Selecting a list normally clears the task selection (`selectionDidChange`); this one survives
    /// that, as long as `selection` is still what's showing.
    func reveal(task id: UUID, in selection: SidebarSelection) {
        revealing = (id, selection)
        self.selection = selection
        selectedTaskID = id
    }

    /// The sidebar selection changed: start with no task selected, unless one is being revealed there.
    func selectionDidChange() {
        defer { revealing = nil }
        if let revealing, revealing.selection == selection, selectedTaskID == revealing.taskID { return }
        selectedTaskIDs = []
    }

    /// Set by `reveal` until the selection change it causes has been handled.
    @ObservationIgnored private var revealing: (taskID: UUID, selection: SidebarSelection)?

    /// The single selected task, if exactly one is selected. Setting it replaces the selection.
    var selectedTaskID: UUID? {
        get { selectedTaskIDs.count == 1 ? selectedTaskIDs.first : nil }
        set { selectedTaskIDs = newValue.map { [$0] } ?? [] }
    }
    var searchText = ""
    /// The create/edit sheet for a folder, list or tag.
    var organizationEditor: OrganizationEditRequest?
    /// The quick-add sheet (⌘N, "+").
    /// iOS: Settings is a sheet over the whole window, above the theme rebuild (D50).
    var isSettingsPresented = false
    var isQuickAddPresented = false {
        didSet { if !isQuickAddPresented { quickAddPlacement = nil } }
    }
    /// Where the sheet's tasks go; nil follows the selection. The sidebar's "+" uses the Inbox.
    var quickAddPlacement: NewTaskPlacement?

    func presentQuickAdd(placement: NewTaskPlacement? = nil) {
        quickAddPlacement = placement
        isQuickAddPresented = true
    }
    /// Set to open the schedule picker for these tasks ("Schedule…" in menus and swipe actions).
    var scheduleRequest: ScheduleRequest?
    /// The "Completed … Undo" toast after checking tasks off; replaced by the next completion.
    var completionToast: CompletionToast?
    /// View Options → Filter by Tag; cleared when the sidebar selection changes.
    var tagFilter: UUID?
    /// Set to show and focus the search field (⌘F).
    var isSearchPresented = false

    private(set) var today: LocalDay
    /// The agenda's view mode, remembered on this device (§5.7).
    var agendaMode: AgendaMode = AgendaMode(rawValue: UserDefaults.standard.string(forKey: "agendaMode") ?? "") ?? .week
    {
        didSet { UserDefaults.standard.set(agendaMode.rawValue, forKey: "agendaMode") }
    }
    /// Overdue tasks offered in the rollover sheet; non-nil presents it (§5.6).
    var rolloverTaskIDs: [UUID]?
    /// For `.sheet(isPresented: $appState.isRolloverPresented)`. A hand-built `Binding(get:)` would read
    /// `rolloverTaskIDs` outside the view's body, so Observation wouldn't re-render the view when it changes.
    var isRolloverPresented: Bool {
        get { rolloverTaskIDs != nil }
        set { if !newValue { rolloverTaskIDs = nil } }
    }

    /// The device calendar with the week-start preference applied. Refreshed with `refreshToday()`.
    private(set) var calendar: Calendar = AppState.storedSettings.calendar(.autoupdatingCurrent)

    /// Preferences as stored on this device, for reads that happen before `SettingsStore` is wired in.
    static var storedSettings: DaylineSettings { DaylineSettings(values: UserDefaults.standard.object(forKey:)) }

    /// The app's clock (`AppClock`). Everything in the app layer that needs "now" reads this.
    func now() -> Date { AppClock.now() }

    var dayEndsAtHour: Int {
        UserDefaults.standard.object(forKey: SettingsKey.dayEndsAtHour) as? Int ?? LogicalDay.defaultDayEndsAtHour
    }

    /// What the parser needs from the clock and preferences, read now (typed dates in the schedule picker).
    func parserContext(now: Date? = nil) -> ParserContext {
        ParserContext(
            now: now ?? self.now(), calendar: calendar, locale: .autoupdatingCurrent, dayEndsAtHour: dayEndsAtHour)
    }

    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// List windows each have an AppState; closing one must not leave its observers and timer running.
    isolated deinit {
        ticker?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    init() {
        today = LogicalDay.today(
            now: AppClock.now(), calendar: .autoupdatingCurrent,
            dayEndsAtHour: UserDefaults.standard.object(forKey: SettingsKey.dayEndsAtHour) as? Int
                ?? LogicalDay.defaultDayEndsAtHour)
        observeTimeChanges()
        scheduleTicker()
    }

    /// Recomputes `today` and re-arms the rollover timer.
    func refreshToday() {
        let configured = Self.storedSettings.calendar(.autoupdatingCurrent)
        if configured.firstWeekday != calendar.firstWeekday { calendar = configured }
        let current = LogicalDay.today(now: now(), calendar: calendar, dayEndsAtHour: dayEndsAtHour)
        if current != today { today = current }
        scheduleTicker()
    }

    private func scheduleTicker() {
        ticker?.cancel()
        let now = now()
        let boundary = RolloverClock.nextBoundary(after: now, calendar: calendar, dayEndsAtHour: dayEndsAtHour)
        ticker = Task { [weak self] in
            // Sleep can overshoot while the device is asleep; the notifications below catch that case.
            try? await Task.sleep(for: .seconds(max(1, boundary.timeIntervalSince(now) + 1)))
            guard !Task.isCancelled else { return }
            self?.refreshToday()
        }
    }

    private func observeTimeChanges() {
        var names: [Notification.Name] = [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
        #if canImport(UIKit)
            names.append(UIApplication.significantTimeChangeNotification)
        #endif
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshToday() }
            }
        }
    }
}

/// Tasks the schedule picker should edit. A fresh `id` per request, so asking again re-presents it.
struct ScheduleRequest: Identifiable, Equatable {
    let id = UUID()
    let taskIDs: Set<UUID>
}

/// What the organization editor sheet creates or edits.
enum OrganizationEditRequest: Identifiable, Hashable {
    case newFolder
    case newList(folderID: UUID?)
    case newTag
    case folder(UUID)
    case list(UUID)
    case tag(UUID)

    var id: Self { self }
}

/// The app's clock: `Date()`, shifted in DEBUG by "Advance Logical Day" so rollover can be tested on demand.
/// Nonisolated so repositories' `now` closures can read it.
enum AppClock {
    #if DEBUG
        nonisolated(unsafe) static var offset: TimeInterval = 0
    #endif

    static func now() -> Date {
        #if DEBUG
            Date().addingTimeInterval(offset)
        #else
            Date()
        #endif
    }
}
