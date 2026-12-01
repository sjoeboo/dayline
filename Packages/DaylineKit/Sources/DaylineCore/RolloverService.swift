import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// What to do with one overdue task in the rollover sheet (PROJECT.md §5.6, D11).
public enum RolloverAction: Hashable, Sendable {
    case today
    case tomorrow
    case date(LocalDay)
    /// Clears the whole schedule, as "No Date" does everywhere (D25).
    case removeDate
    case leave
}

/// The rollover sheet's per-task default (a setting).
public enum RolloverDefault: String, CaseIterable, Sendable, Identifiable {
    case today, tomorrow, leave

    public var id: String { rawValue }

    public var action: RolloverAction {
        switch self {
        case .today: .today
        case .tomorrow: .tomorrow
        case .leave: .leave
        }
    }
}

/// End-of-day rollover (PROJECT.md §5.6, D11): finds open tasks due before the logical today and applies the
/// user's choices. Nothing here reads the clock; callers pass `now` and the calendar.
///
/// `lastCheckDay` is per-device (UserDefaults): each device may prompt once per logical day, and a device whose
/// overdue tasks were already rescheduled elsewhere finds nothing to show.
@MainActor
public struct RolloverService {
    public let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date) {
        self.context = context
        self.now = now
    }

    /// Whether this device should look for overdue tasks: rollover is on and it hasn't checked this logical day.
    public static func isDue(lastCheckDay: LocalDay?, today: LocalDay, enabled: Bool) -> Bool {
        guard enabled else { return false }
        guard let lastCheckDay else { return true }
        return lastCheckDay < today
    }

    /// The tasks to offer, oldest due day first; empty if it isn't time to prompt or nothing is overdue.
    public func pendingRollover(
        now: Date, calendar: Calendar, settings: DaylineSettings, lastCheckDay: LocalDay?
    ) throws -> [TodoTask] {
        let today = LogicalDay.today(now: now, calendar: calendar, dayEndsAtHour: settings.dayEndsAtHour)
        guard Self.isDue(lastCheckDay: lastCheckDay, today: today, enabled: settings.rolloverEnabled) else {
            return []
        }
        return try overdue(today: today)
    }

    /// Open tasks due before `today`, whatever the last check (to refresh an open sheet).
    public func overdue(today: LocalDay) throws -> [TodoTask] {
        try context.fetch(TaskQueries.overdue(today))
    }

    /// Applies the choices. Rescheduled tasks keep their time and duration, and their subtasks are unchecked; a
    /// repeating task moves only its current occurrence (the rule stays). Tasks without a decision, or with
    /// `.leave`, aren't touched. Returns how many tasks changed.
    @discardableResult
    public func apply(_ decisions: [UUID: RolloverAction], today: LocalDay) throws -> Int {
        let ids = Array(decisions.keys)
        let tasks = try context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { ids.contains($0.id) }))
        let stamp = now()
        var changed = 0
        for task in tasks {
            guard let action = decisions[task.id], action != .leave else { continue }
            var draft = ScheduleDraft(task: task)
            switch action {
            case .today: draft.setDay(today)
            case .tomorrow: draft.setDay(today.adding(days: 1))
            case .date(let day): draft.setDay(day)
            case .removeDate: draft.setDay(nil)
            case .leave: continue
            }
            // `setDay` would rebuild a preset repeat for the new day; rollover moves the occurrence, not the series.
            let rule = task.recurrenceRule
            draft.write(to: task)
            if action != .removeDate { task.recurrenceRule = rule }
            for subtask in task.subtasks ?? [] { subtask.isCompleted = false }
            task.updatedAt = stamp
            changed += 1
        }
        if changed > 0 { try context.save() }
        return changed
    }
}
