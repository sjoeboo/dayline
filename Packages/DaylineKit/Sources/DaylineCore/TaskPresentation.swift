import DaylineModels
import DaylineRecurrence
import Foundation

/// Every user preference (PROJECT.md §5.12, D16), with its default. Where each one is stored, and whether it syncs, is
/// in `SettingsRegistry`; `init(values:)` / `values()` convert to and from stored values.
public struct DaylineSettings: Equatable, Sendable {
    // General
    /// New tasks created outside a list (Today, Upcoming, All, Agenda) go here; nil = Inbox.
    public var defaultListID: UUID?
    /// 0 = the system's first weekday, else 1 (Sunday) … 7 (Saturday).
    public var weekStart = 0
    /// Which view opens at launch (device-local).
    public var launchView = LaunchView.today

    // Tasks
    public var defaultPriority = Priority.none
    /// Show completed tasks at the bottom of lists (Inbox, lists, tags, All).
    public var showCompleted = false
    /// Each view's sort (D43).
    public var viewSorts = ViewSorts()
    /// Completing the last open subtask completes the parent (off by default).
    public var autoCompleteParentWhenSubtasksDone = false
    /// Un-check subtasks when a repeating task advances (D10).
    public var resetSubtasksOnRepeat = true

    // Rollover (D11)
    public var dayEndsAtHour = LogicalDay.defaultDayEndsAtHour
    /// Offer to reschedule overdue tasks on the first open of a new logical day (§5.6).
    public var rolloverEnabled = true
    /// The rollover sheet's default choice for each task.
    public var rolloverDefault = RolloverDefault.today

    // Agenda
    /// Agenda length of a timed task without a duration (D13).
    public var defaultDuration = 30
    public var showDismissedEvents = false

    // Notifications (§5.9). `enabled` is device-local; the rest sync.
    public var notifications = NotificationSettings()

    // Appearance
    public var appearance = AppearancePreference.system
    /// The color theme (D50); `appearance` picks its light or dark variant. With a `darkTheme`, this is the light
    /// appearance's theme only.
    public var theme = DaylineTheme.system
    /// The dark appearance's theme when it differs from `theme`; nil = `theme` for both. Stored as "" when nil.
    public var darkTheme: DaylineTheme?
    /// A palette key or `#RRGGBB`; empty = the system accent.
    public var accentColor = ""
    public var compactRows = false
    /// macOS: the system-wide shortcut for the floating Quick Add panel (a `GlobalShortcut` raw value).
    public var globalQuickAddShortcut = GlobalShortcut.controlOptionSpace.rawValue
    public var showListColorInRows = true
    /// macOS: an icon in the menu bar, and what clicking it does.
    public var showMenuBarIcon = true
    public var menuBarAction = MenuBarAction.quickAdd

    public init() {}

    /// The themes each appearance draws with (D50).
    public var themes: ThemeChoice { ThemeChoice(light: theme, dark: darkTheme ?? theme) }

    /// The view the app opens to.
    public enum LaunchView: String, CaseIterable, Sendable, Identifiable {
        case inbox, today, upcoming, agenda
        public var id: String { rawValue }
        public var selection: SidebarSelection {
            switch self {
            case .inbox: .smart(.inbox)
            case .today: .smart(.today)
            case .upcoming: .smart(.upcoming)
            case .agenda: .agenda
            }
        }
    }

    /// Reads stored values; anything missing or of the wrong type keeps its default.
    public init(values: (String) -> Any?) {
        func value<T>(_ key: String) -> T? { values(key) as? T }
        defaultListID = (value(SettingsKey.defaultListID) as String?).flatMap(UUID.init(uuidString:))
        weekStart = (value(SettingsKey.weekStart) as Int?).map { (0...7).contains($0) ? $0 : 0 } ?? weekStart
        launchView = (value(SettingsKey.launchView) as String?).flatMap(LaunchView.init) ?? launchView
        defaultPriority = (value(SettingsKey.defaultPriority) as Int?).flatMap(Priority.init) ?? defaultPriority
        showCompleted = value(SettingsKey.showCompleted) ?? showCompleted
        viewSorts = (value(SettingsKey.viewSorts) as String?).map(ViewSorts.init(encoded:)) ?? viewSorts
        autoCompleteParentWhenSubtasksDone = value(SettingsKey.autoCompleteParent) ?? autoCompleteParentWhenSubtasksDone
        resetSubtasksOnRepeat = value(SettingsKey.resetSubtasksOnRepeat) ?? resetSubtasksOnRepeat
        dayEndsAtHour = (value(SettingsKey.dayEndsAtHour) as Int?).map { min(max($0, 0), 23) } ?? dayEndsAtHour
        rolloverEnabled = value(SettingsKey.rolloverEnabled) ?? rolloverEnabled
        rolloverDefault =
            (value(SettingsKey.rolloverDefault) as String?).flatMap(RolloverDefault.init) ?? rolloverDefault
        defaultDuration =
            (value(SettingsKey.defaultDuration) as Int?).map { min(max($0, 5), 24 * 60) } ?? defaultDuration
        showDismissedEvents = value(SettingsKey.showDismissedEvents) ?? showDismissedEvents
        notifications.enabled = value(SettingsKey.notificationsEnabled) ?? notifications.enabled
        notifications.remindAtDueTime = value(SettingsKey.remindAtDueTime) ?? notifications.remindAtDueTime
        notifications.remindAllDayTasks = value(SettingsKey.remindAllDayTasks) ?? notifications.remindAllDayTasks
        notifications.allDayReminderMinute =
            value(SettingsKey.allDayReminderMinute) ?? notifications.allDayReminderMinute
        notifications.defaultOffset =
            (value(SettingsKey.defaultReminderOffset) as Int?).map { max($0, 0) }
            ?? notifications.defaultOffset
        appearance = (value(SettingsKey.appearance) as String?).flatMap(AppearancePreference.init) ?? appearance
        theme = (value(SettingsKey.theme) as String?).flatMap(DaylineTheme.init) ?? theme
        darkTheme = (value(SettingsKey.darkTheme) as String?).flatMap(DaylineTheme.init)
        accentColor = value(SettingsKey.accentColorHex) ?? accentColor
        compactRows = value(SettingsKey.compactRows) ?? compactRows
        globalQuickAddShortcut =
            (value(SettingsKey.globalQuickAddShortcut) as String?).flatMap(GlobalShortcut.init)?.rawValue
            ?? globalQuickAddShortcut
        showListColorInRows = value(SettingsKey.showListColorInRows) ?? showListColorInRows
        showMenuBarIcon = value(SettingsKey.showMenuBarIcon) ?? showMenuBarIcon
        menuBarAction = (value(SettingsKey.menuBarAction) as String?).flatMap(MenuBarAction.init) ?? menuBarAction
    }

    /// Every setting as a stored value, keyed by `SettingsKey`.
    public func values() -> [String: Any] {
        [
            SettingsKey.defaultListID: defaultListID?.uuidString ?? "",
            SettingsKey.weekStart: weekStart,
            SettingsKey.launchView: launchView.rawValue,
            SettingsKey.defaultPriority: defaultPriority.rawValue,
            SettingsKey.showCompleted: showCompleted,
            SettingsKey.viewSorts: viewSorts.encoded,
            SettingsKey.autoCompleteParent: autoCompleteParentWhenSubtasksDone,
            SettingsKey.resetSubtasksOnRepeat: resetSubtasksOnRepeat,
            SettingsKey.dayEndsAtHour: dayEndsAtHour,
            SettingsKey.rolloverEnabled: rolloverEnabled,
            SettingsKey.rolloverDefault: rolloverDefault.rawValue,
            SettingsKey.defaultDuration: defaultDuration,
            SettingsKey.showDismissedEvents: showDismissedEvents,
            SettingsKey.notificationsEnabled: notifications.enabled,
            SettingsKey.remindAtDueTime: notifications.remindAtDueTime,
            SettingsKey.remindAllDayTasks: notifications.remindAllDayTasks,
            SettingsKey.allDayReminderMinute: notifications.allDayReminderMinute,
            SettingsKey.defaultReminderOffset: notifications.defaultOffset,
            SettingsKey.appearance: appearance.rawValue,
            SettingsKey.theme: theme.rawValue,
            SettingsKey.darkTheme: darkTheme?.rawValue ?? "",
            SettingsKey.accentColorHex: accentColor,
            SettingsKey.compactRows: compactRows,
            SettingsKey.globalQuickAddShortcut: globalQuickAddShortcut,
            SettingsKey.showListColorInRows: showListColorInRows,
            SettingsKey.showMenuBarIcon: showMenuBarIcon,
            SettingsKey.menuBarAction: menuBarAction.rawValue,
        ]
    }

    /// The calendar with the week-start preference applied.
    public func calendar(_ base: Calendar) -> Calendar {
        var calendar = base
        if weekStart != 0 { calendar.firstWeekday = weekStart }
        return calendar
    }
}

/// The schedule chips in the picker (all cases) and the shorter list in swipe actions and context menus
/// (`menuChoices`). PROJECT.md §5.2, §5.3.
public enum QuickSchedule: String, CaseIterable, Sendable, Identifiable {
    case today, tomorrow, thisWeekend, nextWeek, noDate

    /// What context menus and the swipe dialog offer; "Schedule…" opens the full picker for the rest.
    public static let menuChoices: [QuickSchedule] = [.today, .tomorrow, .nextWeek, .noDate]

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .thisWeekend: "This Weekend"
        case .nextWeek: "Next Week"
        case .noDate: "No Date"
        }
    }

    public var symbolName: String {
        switch self {
        case .today: "sun.max"
        case .tomorrow: "sunrise"
        case .thisWeekend: "sofa"
        case .nextWeek: "calendar.badge.plus"
        case .noDate: "calendar.badge.minus"
        }
    }

    /// The first of `choices` that lands on `dueDay`, so a chip row can show which one the task is set to. Nil when
    /// none does (a task due Thursday matches no chip). An undated task matches `.noDate`.
    public static func matching(
        _ dueDay: LocalDay?, among choices: [QuickSchedule] = menuChoices, today: LocalDay, firstWeekday: Int
    ) -> QuickSchedule? {
        choices.first { $0.day(today: today, firstWeekday: firstWeekday) == dueDay }
    }

    /// The day this choice means. "Next week" is the first day of next week, like the quick-add parser (D23).
    /// "This weekend" is the coming Saturday, or today when today is already Saturday or Sunday.
    public func day(today: LocalDay, firstWeekday: Int) -> LocalDay? {
        switch self {
        case .today: return today
        case .tomorrow: return today.adding(days: 1)
        case .thisWeekend:
            let weekday = Weekday(today)
            return weekday == .saturday || weekday == .sunday
                ? today : today.adding(days: Weekday.saturday.rawValue - weekday.rawValue)
        case .nextWeek:
            let offset = Weekday(today).position(inWeekStartingOn: firstWeekday)
            return today.adding(days: 7 - offset)
        case .noDate: return nil
        }
    }
}

/// What a task row shows on its metadata line (PROJECT.md §5.2). Computed here so views only lay it out.
public struct TaskRowMetadata: Equatable {
    public enum DueState: Equatable { case overdue, today, later }

    public struct SubtaskProgress: Equatable {
        public let done: Int
        public let total: Int
        public var text: String { "\(done)/\(total)" }
    }

    public var dueDay: LocalDay?
    public var dueTime: TimeOfDay?
    public var dueState: DueState?
    /// The row sits under a header that already names its due day (Today's "Today" section, an Upcoming day), so
    /// only the time is worth showing.
    public var hidesDueDay: Bool
    public var isRepeating: Bool
    /// The task's list, unless the row is already shown inside that list (or the task is in the Inbox).
    public var listName: String?
    public var listColorHex: String?
    public var tagNames: [String]
    /// Stored colors of `tagNames`, same order.
    public var tagColors: [String?]
    public var subtasks: SubtaskProgress?
    public var hasNotes: Bool
    /// A timed task's duration, and when it ends if that's the same day (D48).
    public var durationMinutes: Int?
    public var endTime: TimeOfDay?

    /// - Parameters:
    ///   - contextListID: The list being displayed, if any.
    ///   - contextDay: The day the row's section header shows, if any.
    public init(task: TodoTask, today: LocalDay, contextListID: UUID?, contextDay: LocalDay? = nil) {
        dueDay = task.dueLocalDay
        dueTime = task.dueTime
        hidesDueDay = dueDay != nil && dueDay == contextDay
        if let day = dueDay, !task.isCompleted {
            dueState = day < today ? .overdue : (day == today ? .today : .later)
        } else if dueDay != nil {
            dueState = .later
        }
        isRepeating = task.isRepeating
        if let list = task.list, list.id != contextListID {
            listName = NameIcon.split(list.name).title
            listColorHex = list.colorHex
        }
        tagNames = task.orderedTags.map(\.name)
        tagColors = task.orderedTags.map(\.colorHex)
        let subtaskList = task.subtasks ?? []
        subtasks =
            subtaskList.isEmpty
            ? nil : SubtaskProgress(done: subtaskList.count { $0.isCompleted }, total: subtaskList.count)
        hasNotes = !task.notesMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        durationMinutes = TaskCardMetrics.duration(of: task)
        if let start = dueTime, let minutes = durationMinutes {
            endTime = TimeOfDay(minutes: start.minutes + minutes)
        }
    }

    /// Whether the line shows a date or time: a hidden day with no time shows nothing.
    public var showsDue: Bool { dueDay != nil && (!hidesDueDay || dueTime != nil) }

    public var isEmpty: Bool {
        !showsDue && !isRepeating && listName == nil && tagNames.isEmpty && subtasks == nil && !hasNotes
    }
}

/// Autocomplete for the tag token field.
public enum TagSuggestions {
    /// Tags matching `query` (case/diacritic-insensitive, `@` optional), prefix matches first, excluding tags
    /// already on the task. An empty query lists every remaining tag.
    public static func suggestions(
        for query: String, in tags: [Tag], excluding excluded: Set<UUID>, limit: Int = 8
    ) -> [Tag] {
        let needle = key(OrganizationRepository.normalizedTagName(query))
        let candidates = tags.filter { !excluded.contains($0.id) }.sorted { $0.sortOrder < $1.sortOrder }
        guard !needle.isEmpty else { return Array(candidates.prefix(limit)) }
        let prefix = candidates.filter { key($0.name).hasPrefix(needle) }
        let contains = candidates.filter { !key($0.name).hasPrefix(needle) && key($0.name).contains(needle) }
        return Array((prefix + contains).prefix(limit))
    }

    /// The name to offer as "Create tag …", or nil if the query is empty or an existing tag already matches it.
    public static func creatableName(for query: String, in tags: [Tag]) -> String? {
        let name = OrganizationRepository.normalizedTagName(query)
        guard !name.isEmpty, !tags.contains(where: { key($0.name) == key(name) }) else { return nil }
        return name
    }

    private static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
