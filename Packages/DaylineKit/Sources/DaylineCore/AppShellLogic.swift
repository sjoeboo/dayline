import DaylineModels
import DaylineRecurrence
import Foundation

/// Where a task created with ⌘N / "+" goes, given what's selected.
public struct NewTaskPlacement: Equatable, Sendable {
    public var listID: UUID?
    public var tagID: UUID?
    public var dueDay: LocalDay?
    /// A time to go with `dueDay` (an empty agenda slot was clicked).
    public var dueMinute: Int?
    /// Priority for tasks that don't type one (the "default priority" setting).
    public var priority: Priority

    public init(
        listID: UUID? = nil, tagID: UUID? = nil, dueDay: LocalDay? = nil, dueMinute: Int? = nil,
        priority: Priority = .none
    ) {
        self.listID = listID
        self.tagID = tagID
        self.dueDay = dueDay
        self.dueMinute = dueMinute
        self.priority = priority
    }

    /// `for(_:today:)` plus the "default list" and "default priority" settings. The default list applies only where
    /// the view doesn't imply one (Today, Upcoming, All, Agenda); the Inbox stays the Inbox.
    public static func `for`(_ selection: SidebarSelection?, today: LocalDay, settings: DaylineSettings)
        -> NewTaskPlacement
    {
        var placement = Self.for(selection, today: today)
        placement.priority = settings.defaultPriority
        switch selection {
        case .smart(.today), .smart(.upcoming), .smart(.all), .agenda, nil:
            if placement.listID == nil { placement.listID = settings.defaultListID }
        default:
            break
        }
        return placement
    }

    /// The iPhone sidebar's "+": into the selected list or tag (on iPhone a selection there means that list is the
    /// screen in front), otherwise the Inbox. Smart lists don't apply: the sidebar's "+" isn't "add for today".
    public static func sidebarButton(_ selection: SidebarSelection?, settings: DaylineSettings) -> NewTaskPlacement {
        switch selection {
        case .list(let id): NewTaskPlacement(listID: id, priority: settings.defaultPriority)
        case .tag(let id): NewTaskPlacement(tagID: id, priority: settings.defaultPriority)
        default: NewTaskPlacement(priority: settings.defaultPriority)
        }
    }

    /// Today → due today; Upcoming → due tomorrow; a list or tag → in it; everything else → the Inbox.
    public static func `for`(_ selection: SidebarSelection?, today: LocalDay) -> NewTaskPlacement {
        switch selection {
        case .smart(.today), .agenda: NewTaskPlacement(dueDay: today)
        case .smart(.upcoming): NewTaskPlacement(dueDay: today.adding(days: 1))
        case .list(let id): NewTaskPlacement(listID: id)
        case .tag(let id): NewTaskPlacement(tagID: id)
        case .smart(.inbox), .smart(.all), .smart(.completed), nil: NewTaskPlacement()
        }
    }
}

/// Tasks grouped under a day heading.
public struct DaySection: Identifiable {
    public let day: LocalDay
    public let tasks: [TodoTask]
    public var id: String { day.string }
}

/// Splits query results into the sections the smart lists show.
public enum TaskGrouping {
    /// Today's view: overdue first, then due today (PROJECT.md §5.1).
    public static func splitToday(_ tasks: [TodoTask], today: LocalDay) -> (overdue: [TodoTask], today: [TodoTask]) {
        var overdue: [TodoTask] = []
        var dueToday: [TodoTask] = []
        for task in tasks {
            guard let day = task.dueLocalDay else { continue }
            if LogicalDay.isOverdue(day, today: today) {
                overdue.append(task)
            } else if day == today {
                dueToday.append(task)
            }
        }
        return (overdue, dueToday)
    }

    /// One section per due day, in day order, keeping each day's task order. Undated tasks are left out.
    public static func byDay(_ tasks: [TodoTask]) -> [DaySection] {
        var order: [LocalDay] = []
        var groups: [LocalDay: [TodoTask]] = [:]
        for task in tasks {
            guard let day = task.dueLocalDay else { continue }
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(task)
        }
        return order.sorted().map { DaySection(day: $0, tasks: groups[$0]!) }
    }
}

/// Search within the current list: case-, diacritic- and width-insensitive match on title or notes.
public enum TaskSearch {
    public static func matches(title: String, notes: String, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        return title.range(of: needle, options: options) != nil || notes.range(of: needle, options: options) != nil
    }

    /// Search with the field's tokens (`SearchQuery`, D37). `today` resolves `due:` tokens.
    public static func filter(_ tasks: [TodoTask], query: String, today: LocalDay) -> [TodoTask] {
        let parsed = SearchQuery(query)
        guard !parsed.isEmpty else { return tasks }
        return tasks.filter { parsed.matches($0, today: today) }
    }

    /// The tasks carrying the tag with `tagID`; all of them when it's nil (§5.1, "filter by tag").
    public static func filter(_ tasks: [TodoTask], tagID: UUID?) -> [TodoTask] {
        guard let tagID else { return tasks }
        return tasks.filter { task in (task.tags ?? []).contains { $0.id == tagID } }
    }
}

/// When the logical day changes, so the UI can refresh "today" exactly then (PROJECT.md D11).
public enum RolloverClock {
    /// The first instant after `now` that belongs to the next logical day: tomorrow's `dayEndsAtHour`:00, or the
    /// first valid instant after it if a DST jump skips that hour.
    public static func nextBoundary(after now: Date, calendar: Calendar, dayEndsAtHour: Int) -> Date {
        let hour = min(max(dayEndsAtHour, 0), 23)
        let today = LogicalDay.today(now: now, calendar: calendar, dayEndsAtHour: hour)
        return today.adding(days: 1).date(at: TimeOfDay(hour: hour)!, in: calendar)
    }
}

/// Theme preference. Stored as its raw value; the UI to change it arrives with Settings (prompt 15).
public enum AppearancePreference: String, CaseIterable, Sendable {
    case system, light, dark
}

/// Splits a leading emoji off a list or folder name so it can be shown as the icon ("🧹 Chores" → 🧹 + "Chores").
public enum NameIcon {
    public static func split(_ name: String) -> (emoji: String?, title: String) {
        guard let first = name.first, isEmoji(first) else { return (nil, name) }
        let rest = name.dropFirst().trimmingCharacters(in: .whitespaces)
        return (String(first), rest.isEmpty ? name : rest)
    }

    /// `name` with its leading emoji replaced by `emoji`, added if there was none, or removed when `emoji` is nil.
    /// "🧹 Chores" + "🧺" → "🧺 Chores"; "Chores" + "🧺" → "🧺 Chores"; "🧹 Chores" + nil → "Chores".
    public static func replacingEmoji(in name: String, with emoji: String?) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let current = split(trimmed)
        // A name that's only an emoji has no title of its own.
        let title = current.emoji != nil && current.title == trimmed ? "" : current.title
        guard let emoji, !emoji.isEmpty else { return title }
        return title.isEmpty ? emoji : "\(emoji) \(title)"
    }

    /// The last emoji typed into `text` (an emoji field may receive several), or nil if there's none.
    public static func lastEmoji(in text: String) -> String? {
        text.last(where: isEmoji).map(String.init)
    }

    static func isEmoji(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        // Digits, # and * are "emoji" only as keycaps; require presentation or a multi-scalar sequence.
        return scalar.properties.isEmojiPresentation
            || (scalar.properties.isEmoji && character.unicodeScalars.count > 1 && !scalar.properties.isASCIIHexDigit)
    }
}

extension TaskList {
    /// Open tasks in this list, for sidebar badges.
    public var openTaskCount: Int { (tasks ?? []).count { !$0.isCompleted } }
}

extension TodoTask {
    /// The `dayline://task/<id>` link for this task.
    public var deepLink: DeepLink { .task(id) }
}

extension Folder {
    /// Unarchived lists in sidebar order.
    public var visibleLists: [TaskList] {
        (lists ?? []).filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }
    }
}

/// The "view options" sort for a task list (PROJECT.md §5.1). Ties keep manual order.
public enum TaskSort: String, CaseIterable, Sendable, Identifiable {
    case manual, dueDate, priority

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .manual: "Manual"
        case .dueDate: "Due Date"
        case .priority: "Priority"
        }
    }

    public func sorted(_ tasks: [TodoTask]) -> [TodoTask] {
        let manual = tasks.enumerated().sorted { ($0.element.sortOrder, $0.offset) < ($1.element.sortOrder, $1.offset) }
            .map(\.element)
        switch self {
        case .manual:
            return manual
        case .dueDate:
            // Dated before undated; all-day before timed on the same day.
            return manual.enumerated().sorted { lhs, rhs in
                let left = (lhs.element.dueDay ?? "~", lhs.element.dueMinute ?? -1, lhs.offset)
                let right = (rhs.element.dueDay ?? "~", rhs.element.dueMinute ?? -1, rhs.offset)
                return left < right
            }.map(\.element)
        case .priority:
            return manual.enumerated().sorted { lhs, rhs in
                (-lhs.element.priority, lhs.offset) < (-rhs.element.priority, rhs.offset)
            }.map(\.element)
        }
    }
}

extension TaskGrouping {
    /// Open tasks, then completed ones (most recently completed first), for "show completed".
    public static func partitionCompleted(_ tasks: [TodoTask]) -> (open: [TodoTask], completed: [TodoTask]) {
        let open = tasks.filter { !$0.isCompleted }
        let completed = tasks.filter(\.isCompleted).sorted {
            ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast)
        }
        return (open, completed)
    }
}

/// The sort each view uses (D43). A view keeps the sort you last picked for it, on every device; one you haven't
/// changed uses `defaultSort(for:)`. Stored as one string, `view=sort` pairs separated by `;`, so it fits the settings
/// store and the export.
public struct ViewSorts: Equatable, Sendable {
    /// Only the views whose sort differs from their default.
    public private(set) var chosen: [String: TaskSort] = [:]

    public init() {}

    /// Reads `encoded`; unknown sorts and malformed pairs are skipped.
    public init(encoded: String) {
        for pair in encoded.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, let sort = TaskSort(rawValue: parts[1]) else { continue }
            chosen[parts[0]] = sort
        }
    }

    /// Sorted by key, so equal settings encode the same way on every device.
    public var encoded: String {
        chosen.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.rawValue)" }.joined(separator: ";")
    }

    public func sort(for selection: SidebarSelection) -> TaskSort {
        chosen[Self.key(selection)] ?? Self.defaultSort(for: selection)
    }

    /// Picking a view's default again forgets the choice, so a future change of default reaches it.
    public mutating func set(_ sort: TaskSort, for selection: SidebarSelection) {
        let key = Self.key(selection)
        chosen[key] = sort == Self.defaultSort(for: selection) ? nil : sort
    }

    /// Date order where dates are the point (Today, Upcoming, All); manual where you arrange things yourself.
    public static func defaultSort(for selection: SidebarSelection) -> TaskSort {
        switch selection {
        case .smart(.today), .smart(.upcoming), .smart(.all), .agenda: .dueDate
        case .smart(.inbox), .smart(.completed), .list, .tag: .manual
        }
    }

    static func key(_ selection: SidebarSelection) -> String {
        switch selection {
        case .smart(let list): "smart.\(list.rawValue)"
        case .list(let id): "list.\(id.uuidString)"
        case .tag(let id): "tag.\(id.uuidString)"
        case .agenda: "agenda"
        }
    }
}
