import DaylineRecurrence
import Foundation

extension TodoTask {
    public var priorityLevel: Priority {
        get { Priority(rawValue: priority) ?? .none }
        set { priority = newValue.rawValue }
    }

    public var dueLocalDay: LocalDay? {
        get { dueDay.flatMap(LocalDay.init) }
        set { dueDay = newValue?.string }
    }

    /// nil = all-day.
    public var dueTime: TimeOfDay? {
        get { dueMinute.flatMap { TimeOfDay(minutes: $0) } }
        set { dueMinute = newValue?.minutes }
    }

    /// Minutes before the due time; empty = no reminders.
    public var reminderOffsets: [Int] {
        get { reminderOffsetsData.flatMap { try? JSONDecoder().decode([Int].self, from: $0) } ?? [] }
        set { reminderOffsetsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    /// The decoded recurrence rule, or nil if the task doesn't repeat (or the data can't be read).
    public var recurrenceRule: RecurrenceRule? {
        get { recurrence.flatMap { try? JSONDecoder().decode(RecurrenceRule.self, from: $0) } }
        set { recurrence = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    public var isRepeating: Bool { recurrence != nil }

    /// Subtasks in display order.
    public var orderedSubtasks: [Subtask] {
        (subtasks ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Tags in display order.
    public var orderedTags: [Tag] {
        (tags ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }
}
