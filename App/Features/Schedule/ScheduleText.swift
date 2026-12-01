import DaylineCore
import DaylineRecurrence
import Foundation

/// Locale-aware labels for the schedule picker.
enum ScheduleText {
    /// "15m", "1h", "1h 30m".
    static func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// "At time of event", "15m before", "1 day before".
    static func reminder(_ offset: Int) -> String {
        switch offset {
        case 0: String(localized: "At time")
        case 24 * 60: String(localized: "1 day before")
        default: String(localized: "\(duration(offset)) before")
        }
    }

    static func reminders(_ offsets: [Int]) -> String {
        offsets.isEmpty ? String(localized: "None") : offsets.map(reminder).formatted(.list(type: .and))
    }

    /// "Tue, Dec 8", "Today, 3:00 PM", "Fri, Dec 4, 3:00 PM–4:00 PM".
    static func summary(_ draft: ScheduleDraft, today: LocalDay, calendar: Calendar) -> String {
        guard let day = draft.dueDay else { return String(localized: "No Date") }
        let dayText = DueText.day(day, today: today, calendar: calendar)
        guard let time = draft.dueTime else { return dayText }
        let start = day.date(at: time, in: calendar)
        let style = Date.FormatStyle(calendar: calendar).hour().minute()
        guard let minutes = draft.durationMinutes else { return "\(dayText), \(start.formatted(style))" }
        let end = start.addingTimeInterval(Double(minutes) * 60)
        return "\(dayText), \(start.formatted(style))–\(end.formatted(style))"
    }

    static func repeatSummary(_ draft: ScheduleDraft, calendar: Calendar) -> String {
        draft.recurrence.map { RecurrenceFormatter.summary(for: $0, anchor: draft.dueDay, calendar: calendar) }
            ?? String(localized: "Never")
    }

    /// "Next: Tue, Dec 8, Thu, Dec 10, Tue, Dec 15".
    static func upcoming(_ days: [LocalDay], calendar: Calendar) -> String? {
        guard !days.isEmpty else { return nil }
        let style = Date.FormatStyle(calendar: calendar).weekday(.abbreviated).month(.abbreviated).day()
        let list = days.map { $0.startDate(in: calendar).formatted(style) }.joined(separator: " · ")
        return String(localized: "Next: \(list)")
    }
}
