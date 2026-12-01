import DaylineModels
import DaylineRecurrence
import Foundation

// Local reminders (PROJECT.md §5.9, D29). The planner decides what should be pending; the app's scheduler diffs that
// against `UNUserNotificationCenter` and adds/removes the minimum. Every device plans from its own store and settings.

/// A task as the planner needs it.
public struct NotificationTaskInput: Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let dueDay: LocalDay
    public let dueMinute: Int?
    public let reminderOffsets: [Int]
    public let listName: String?

    public init(
        id: UUID, title: String, dueDay: LocalDay, dueMinute: Int? = nil, reminderOffsets: [Int] = [],
        listName: String? = nil
    ) {
        self.id = id
        self.title = title
        self.dueDay = dueDay
        self.dueMinute = dueMinute
        self.reminderOffsets = reminderOffsets
        self.listName = listName
    }

    /// nil for completed or undated tasks, which never notify.
    public init?(_ task: TodoTask) {
        guard !task.isCompleted, let day = task.dueLocalDay else { return nil }
        self.init(
            id: task.id, title: task.title, dueDay: day, dueMinute: task.dueMinute,
            reminderOffsets: task.reminderOffsets, listName: task.list.map { NameIcon.split($0.name).title })
    }
}

/// Notification preferences that change what gets planned.
public struct NotificationSettings: Equatable, Sendable {
    /// Device-local master switch.
    public var enabled = true
    /// Timed tasks without their own reminders notify at the due time.
    public var remindAtDueTime = true
    /// All-day tasks without their own reminders notify at `allDayReminderMinute`.
    public var remindAllDayTasks = false
    /// When all-day reminders fire, minutes after midnight (default 09:00).
    public var allDayReminderMinute = 9 * 60
    /// The reminder used when a task has none of its own: minutes before the due time (all-day: before
    /// `allDayReminderMinute`).
    public var defaultOffset = 0

    public init() {}
}

public struct PlannedNotification: Hashable, Sendable, Identifiable {
    /// `task-<uuid>-<offset>`: stable, so re-planning the same reminder doesn't churn requests.
    public let id: String
    public let taskID: UUID
    public let fireDate: Date
    public let title: String
    /// Minutes before the due time (all-day: before the all-day reminder time).
    public let offset: Int
    public let dueDay: LocalDay
    public let dueMinute: Int?
    public let listName: String?

    public static let idPrefix = "task-"

    public static func id(task: UUID, offset: Int) -> String { "\(idPrefix)\(task.uuidString)-\(offset)" }

    /// The task a `task-…` or `snooze-…` request belongs to.
    public static func taskID(fromRequestID id: String) -> UUID? {
        for prefix in [idPrefix, snoozePrefix] where id.hasPrefix(prefix) {
            return UUID(uuidString: String(id.dropFirst(prefix.count).prefix(36)))
        }
        return nil
    }

    /// Snoozes are scheduled directly by the notification action and left alone by the diff (only removed when their
    /// task is gone or done).
    public static let snoozePrefix = "snooze-"
}

public enum NotificationPlanner {
    /// iOS keeps at most 64 pending requests; leave room for snoozes.
    public static let cap = 60

    /// The soonest `cap` reminders that are still in the future.
    public static func plan(
        _ tasks: [NotificationTaskInput], settings: NotificationSettings, now: Date, calendar: Calendar
    ) -> [PlannedNotification] {
        guard settings.enabled else { return [] }
        var planned: [PlannedNotification] = []
        for task in tasks {
            let isAllDay = task.dueMinute == nil
            var offsets = Array(Set(task.reminderOffsets.filter { $0 >= 0 })).sorted()
            if offsets.isEmpty {
                if isAllDay ? settings.remindAllDayTasks : settings.remindAtDueTime {
                    offsets = [settings.defaultOffset]
                }
            }
            guard !offsets.isEmpty else { continue }
            let baseMinute = task.dueMinute ?? settings.allDayReminderMinute
            guard let time = TimeOfDay(minutes: min(max(baseMinute, 0), TimeOfDay.minutesPerDay - 1)) else { continue }
            // DST-safe: the wall-clock time on that day, then minus the offset in real minutes.
            let due = task.dueDay.date(at: time, in: calendar)
            for offset in offsets {
                let fire = due.addingTimeInterval(-Double(offset) * 60)
                guard fire > now else { continue }
                planned.append(
                    PlannedNotification(
                        id: PlannedNotification.id(task: task.id, offset: offset), taskID: task.id, fireDate: fire,
                        title: task.title, offset: offset, dueDay: task.dueDay, dueMinute: task.dueMinute,
                        listName: task.listName))
            }
        }
        return Array(planned.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(cap))
    }
}

/// What's pending in the notification center, reduced to what the diff compares.
public struct PendingNotification: Hashable, Sendable {
    public let id: String
    public let fireDate: Date?
    public let title: String

    public init(id: String, fireDate: Date?, title: String) {
        self.id = id
        self.fireDate = fireDate
        self.title = title
    }
}

public enum NotificationDiff {
    /// The minimal change: add what's missing or changed, remove stale `task-` requests (changed ones are replaced),
    /// and remove snoozes whose task no longer exists or is done (`liveTaskIDs` = open tasks).
    public static func diff(
        desired: [PlannedNotification], pending: [PendingNotification], liveTaskIDs: Set<UUID>
    ) -> (add: [PlannedNotification], remove: [String]) {
        let pendingByID = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let desiredIDs = Set(desired.map(\.id))
        var add: [PlannedNotification] = []
        var remove: [String] = []
        for item in desired {
            if let existing = pendingByID[item.id] {
                let same =
                    existing.title == item.title
                    && existing.fireDate.map { abs($0.timeIntervalSince(item.fireDate)) < 1 } == true
                if same { continue }
                remove.append(item.id)
            }
            add.append(item)
        }
        for request in pending where !desiredIDs.contains(request.id) {
            if request.id.hasPrefix(PlannedNotification.idPrefix) {
                remove.append(request.id)
            } else if request.id.hasPrefix(PlannedNotification.snoozePrefix),
                let task = PlannedNotification.taskID(fromRequestID: request.id), !liveTaskIDs.contains(task)
            {
                remove.append(request.id)
            }
        }
        return (add, remove.sorted())
    }
}

/// The notification actions (§5.9).
public enum NotificationAction: String, CaseIterable, Sendable {
    case complete = "dayline.complete"
    case snooze10 = "dayline.snooze10"
    case snooze60 = "dayline.snooze60"
    case tomorrow = "dayline.tomorrow"

    public static let categoryID = "dayline.task"

    public var snoozeMinutes: Int? {
        switch self {
        case .snooze10: 10
        case .snooze60: 60
        default: nil
        }
    }
}

/// What a notification action does to its task (§5.9). Snoozes don't touch the task; the caller schedules a one-off
/// reminder for the returned number of minutes.
@MainActor
public enum NotificationActionHandler {
    /// - Returns: Snooze minutes, or nil when the action was applied to the task.
    @discardableResult
    public static func apply(
        _ action: NotificationAction, to task: TodoTask, repository: TaskRepository, today: LocalDay
    ) throws -> Int? {
        switch action {
        case .complete:
            // A repeating task advances to its next occurrence instead (D9).
            if !task.isCompleted { try repository.complete(task) }
            return nil
        case .tomorrow:
            try repository.schedule([task], on: today.adding(days: 1))
            return nil
        case .snooze10, .snooze60:
            return action.snoozeMinutes
        }
    }
}
