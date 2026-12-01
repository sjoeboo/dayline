import DaylineModels
import DaylineRecurrence
import Foundation

/// User preferences that change behaviour. Read from storage by the app; the Settings UI arrives in prompt 15.
public struct DaylineSettings: Equatable, Sendable {
    /// Show completed tasks at the bottom of lists (Inbox, lists, tags, All).
    public var showCompleted = false
    /// Completing the last open subtask completes the parent (PROJECT.md §5.12; off by default).
    public var autoCompleteParentWhenSubtasksDone = false
    /// Un-check subtasks when a repeating task advances (D10).
    public var resetSubtasksOnRepeat = true
    /// When the logical day ends (D11).
    public var dayEndsAtHour = LogicalDay.defaultDayEndsAtHour
    /// Offer to reschedule overdue tasks on the first open of a new logical day (§5.6).
    public var rolloverEnabled = true
    /// The rollover sheet's default choice for each task.
    public var rolloverDefault = RolloverDefault.today
    /// Agenda length of a timed task without a duration (D13).
    public var defaultDuration = 30
    /// Notifications (§5.9). `enabled` is device-local; the rest sync.
    public var notifications = NotificationSettings()

    public init() {}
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
    public var isRepeating: Bool
    /// The task's list, unless the row is already shown inside that list (or the task is in the Inbox).
    public var listName: String?
    public var listColorHex: String?
    public var tagNames: [String]
    /// Stored colors of `tagNames`, same order.
    public var tagColors: [String?]
    public var subtasks: SubtaskProgress?
    public var hasNotes: Bool

    /// - Parameter contextListID: The list being displayed, if any.
    public init(task: TodoTask, today: LocalDay, contextListID: UUID?) {
        dueDay = task.dueLocalDay
        dueTime = task.dueTime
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
    }

    public var isEmpty: Bool {
        dueDay == nil && !isRepeating && listName == nil && tagNames.isEmpty && subtasks == nil && !hasNotes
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
