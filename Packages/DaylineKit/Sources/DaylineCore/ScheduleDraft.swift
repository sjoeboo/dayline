import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation

/// The schedule picker's working copy of a task's date, time, duration, repeat and reminders (PROJECT.md §5.3).
///
/// The picker edits a draft and nothing is written until Done, so Cancel is free. The mutating methods keep the
/// draft consistent the same way everywhere:
/// - No day means no time, duration, repeat or reminders ("No Date" clears the whole schedule).
/// - No time means no duration.
/// - Turning on a time or a repeat without a day starts on today (D21: a repeat with no date starts from today).
/// - A preset repeat follows the day: "Weekly" on a Tuesday becomes "Weekly" on Thursday when the day moves.
/// - Editing a repeat moves the day to the rule's first occurrence on or after it, so the series starts on-pattern.
public struct ScheduleDraft: Equatable, Sendable {
    public private(set) var dueDay: LocalDay?
    public private(set) var dueTime: TimeOfDay?
    public private(set) var durationMinutes: Int?
    public private(set) var recurrence: RecurrenceRule?
    /// Minutes before the due time, ascending and unique.
    public private(set) var reminderOffsets: [Int]
    /// Whether the repeat was edited directly (picked, typed or customised), as opposed to only following a day
    /// change. Multi-task commits take the draft's repeat only when it was edited (D25).
    public private(set) var isRecurrenceEdited = false

    /// Equal when the schedule is the same; whether the repeat was edited is bookkeeping, not part of the schedule.
    public static func == (lhs: ScheduleDraft, rhs: ScheduleDraft) -> Bool {
        lhs.dueDay == rhs.dueDay && lhs.dueTime == rhs.dueTime && lhs.durationMinutes == rhs.durationMinutes
            && lhs.recurrence == rhs.recurrence && lhs.reminderOffsets == rhs.reminderOffsets
    }

    // MARK: Picker choices

    /// 9:00, 12:00, 17:00, 20:00.
    public static let timeChoices: [TimeOfDay] = [9, 12, 17, 20].map { TimeOfDay(hour: $0)! }
    /// 15m, 30m, 1h, 2h; anything else is "Custom".
    public static let durationChoices = [15, 30, 60, 120]
    /// At time, 5m, 15m, 30m, 1h and 1 day before.
    public static let reminderChoices = [0, 5, 15, 30, 60, 24 * 60]
    /// The time a new time starts at when the user turns "Time" on.
    public static let defaultTime = TimeOfDay(hour: 9)!
    /// Custom durations step by 5 minutes, from 5 minutes to 24 hours.
    public static let durationRange = 5...(24 * 60)

    public init(
        dueDay: LocalDay? = nil, dueTime: TimeOfDay? = nil, durationMinutes: Int? = nil,
        recurrence: RecurrenceRule? = nil, reminderOffsets: [Int] = []
    ) {
        self.dueDay = dueDay
        self.dueTime = dueTime
        self.durationMinutes = durationMinutes
        self.recurrence = recurrence
        self.reminderOffsets = reminderOffsets
        normalize()
    }

    public init(task: TodoTask) {
        self.init(
            dueDay: task.dueLocalDay, dueTime: task.dueTime, durationMinutes: task.durationMinutes,
            recurrence: task.recurrenceRule, reminderOffsets: task.reminderOffsets)
    }

    // MARK: - Editing

    /// Sets the day; nil clears the whole schedule. A repeat built from a preset is rebuilt for the new day.
    public mutating func setDay(_ day: LocalDay?) {
        if let day, let rule = recurrence, let old = dueDay, old != day {
            recurrence = Self.following(rule, from: old, to: day)
        }
        dueDay = day
        normalize()
    }

    /// Sets the time; nil makes the task all-day. A time with no day lands on `today`.
    public mutating func setTime(_ time: TimeOfDay?, today: LocalDay) {
        if time != nil, dueDay == nil { dueDay = today }
        dueTime = time
        normalize()
    }

    /// Sets the duration (only kept with a time), clamped to `durationRange`.
    public mutating func setDuration(_ minutes: Int?) {
        durationMinutes = minutes.map { min(max($0, Self.durationRange.lowerBound), Self.durationRange.upperBound) }
        normalize()
    }

    /// Sets the repeat. With no day it starts on the first occurrence from `today`; otherwise the day moves to
    /// the first occurrence on or after it.
    public mutating func setRecurrence(_ rule: RecurrenceRule?, today: LocalDay, calendar: Calendar) {
        recurrence = rule
        isRecurrenceEdited = true
        if let rule {
            let start = dueDay ?? today
            dueDay = RecurrenceEngine.firstMatchingOccurrence(
                onOrAfter: start, anchor: start, rule: rule, calendar: calendar)
        }
        normalize()
    }

    /// Applies a repeat preset anchored on the current day (or `today`).
    public mutating func applyPreset(_ preset: RecurrencePreset, today: LocalDay, calendar: Calendar) {
        guard var rule = preset.rule(for: dueDay ?? today) else { return }
        // Switching pattern keeps "repeat from" and the end.
        if let current = recurrence {
            rule.mode = current.mode
            rule.end = current.end
        }
        setRecurrence(rule, today: today, calendar: calendar)
    }

    /// Turns a reminder offset on or off. Needs a day; one is added (today) if missing.
    public mutating func toggleReminder(_ offset: Int, today: LocalDay) {
        if dueDay == nil { dueDay = today }
        if let index = reminderOffsets.firstIndex(of: offset) {
            reminderOffsets.remove(at: index)
        } else {
            reminderOffsets.append(offset)
        }
        normalize()
    }

    // MARK: - Reading

    /// The preset the repeat matches, `.custom` for anything else, nil for no repeat.
    public func preset(today: LocalDay) -> RecurrencePreset? {
        recurrence.map { RecurrencePreset.matching($0, dueDay: dueDay ?? today) }
    }

    /// The next `count` occurrences after the due day, for the "Next: …" preview.
    /// The next few dates of the series, honouring its end. Empty for repeats that count from completion (their dates
    /// depend on when each one is done).
    public func upcomingOccurrences(count: Int = 3, calendar: Calendar) -> [LocalDay] {
        guard let rule = recurrence, let day = dueDay, rule.mode == .fromSchedule else { return [] }
        var dates = RecurrenceEngine.occurrences(after: day, rule: rule, count: count, calendar: calendar)
        switch rule.end {
        case .never: break
        case .until(let last): dates = dates.filter { $0 <= last }
        // `n` left includes the current one, so `n - 1` after it.
        case .count(let left): dates = Array(dates.prefix(max(left - 1, 0)))
        }
        return dates
    }

    // MARK: - Typed schedules

    /// The schedule from typed text such as "every other fri 3pm", using the quick-add grammar (D23) and ignoring
    /// everything that isn't a date, time, duration or repeat. Returns nil if the text has none of those.
    ///
    /// Parts the text doesn't mention are kept (typing "3pm" keeps the day and repeat, or picks the parser's day
    /// when there is none); a typed day moves a preset repeat along with it, as `setDay` does.
    public func applying(_ parsed: ParsedTask) -> ScheduleDraft? {
        guard
            parsed.dueDay != nil || parsed.dueMinute != nil || parsed.durationMinutes != nil
                || parsed.recurrence != nil
        else { return nil }
        var draft = self
        // A time alone gets a day from the parser (its next occurrence on the clock); here it keeps the picked day.
        let typedDay = parsed.tokens.contains { $0.kind == .date || $0.kind == .recurrence }
        if let rule = parsed.recurrence {
            // The parser already put the day on the rule's first occurrence.
            draft.recurrence = rule
            draft.dueDay = parsed.dueDay ?? draft.dueDay
        } else if let day = parsed.dueDay, typedDay || draft.dueDay == nil {
            draft.setDay(day)
        }
        if let time = parsed.dueTime { draft.dueTime = time }
        if let duration = parsed.durationMinutes { draft.durationMinutes = duration }
        draft.normalize()
        return draft
    }

    /// Parses `text` and applies its schedule portion; nil if it has none. `leftover` is the text that wasn't
    /// understood (the parser's title), so the UI can point it out.
    public func applying(text: String, context: ParserContext) -> (draft: ScheduleDraft, leftover: String)? {
        let parsed = QuickAddParser.parse(text, context: context)
        return applying(parsed).map { ($0, parsed.title) }
    }

    // MARK: - Writing

    /// What this draft means for a task whose schedule is `current`, given that editing started from `original`:
    /// only the parts the user changed are taken. With one task `current == original`, so this is the draft itself;
    /// with several, each keeps the parts nobody touched.
    public func merged(into current: ScheduleDraft, editedFrom original: ScheduleDraft) -> ScheduleDraft {
        var result = current
        if dueDay != original.dueDay { result.dueDay = dueDay }
        if dueTime != original.dueTime { result.dueTime = dueTime }
        if durationMinutes != original.durationMinutes { result.durationMinutes = durationMinutes }
        if isRecurrenceEdited {
            if recurrence != original.recurrence { result.recurrence = recurrence }
        } else if dueDay != original.dueDay, let rule = current.recurrence, let old = current.dueDay,
            let day = result.dueDay
        {
            // Only the day was picked: each task's own preset repeat follows its new day (not the first task's).
            result.recurrence = Self.following(rule, from: old, to: day)
        }
        if reminderOffsets != original.reminderOffsets { result.reminderOffsets = reminderOffsets }
        // A task that had no day but gains a time, repeat or reminder takes the draft's day.
        let needsDay = result.dueTime != nil || result.recurrence != nil || !result.reminderOffsets.isEmpty
        if result.dueDay == nil, needsDay { result.dueDay = dueDay }
        result.normalize()
        return result
    }

    /// Writes the draft's fields onto `task`. Doesn't save or stamp `updatedAt`; `TaskRepository` does.
    public func write(to task: TodoTask) {
        task.dueLocalDay = dueDay
        task.dueTime = dueTime
        task.durationMinutes = durationMinutes
        task.recurrenceRule = recurrence
        task.reminderOffsets = reminderOffsets
    }

    /// A preset-shaped rule rebuilt for a new day ("Weekly" on Tuesday → on Thursday), keeping mode and end;
    /// custom rules stay as they are.
    static func following(_ rule: RecurrenceRule, from old: LocalDay, to day: LocalDay) -> RecurrenceRule {
        let preset = RecurrencePreset.matching(rule, dueDay: old)
        guard var rebuilt = preset.rule(for: day) else { return rule }
        rebuilt.mode = rule.mode
        rebuilt.end = rule.end
        return rebuilt
    }

    private mutating func normalize() {
        if dueDay == nil {
            dueTime = nil
            recurrence = nil
            reminderOffsets = []
        }
        if dueTime == nil { durationMinutes = nil }
        reminderOffsets = Array(Set(reminderOffsets.filter { $0 >= 0 })).sorted()
    }
}

extension RecurrenceRule {
    /// A custom-editor rule of `frequency` every `interval`, keeping this rule's pattern where it still applies and
    /// filling the rest from `anchor` (weekly on its weekday, monthly on its date, yearly on its month and day).
    /// Keeps "repeat from" and the end (D35).
    public func with(frequency: Frequency, interval: Int, anchor: LocalDay) -> RecurrenceRule {
        var rule = pattern(frequency: frequency, interval: interval, anchor: anchor)
        rule.mode = mode
        rule.end = end
        return rule
    }

    private func pattern(frequency: Frequency, interval: Int, anchor: LocalDay) -> RecurrenceRule {
        let current = resolved(anchor: anchor)
        switch frequency {
        case .daily:
            return RecurrenceRule(frequency: .daily, interval: interval)
        case .weekly:
            let weekdays = self.frequency == .weekly ? current.weekdays : nil
            return .weekly(on: weekdays ?? [Weekday(anchor)], every: interval)
        case .monthly:
            let pattern = self.frequency == .monthly ? current.monthly : nil
            return .monthly(pattern ?? .dayOfMonth(anchor.day), every: interval)
        case .yearly:
            let date = self.frequency == .yearly ? current.yearly : nil
            return .yearly(month: date?.month ?? anchor.month, day: date?.day ?? anchor.day, every: interval)
        }
    }
}
