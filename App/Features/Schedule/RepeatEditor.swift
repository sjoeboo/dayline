import DaylineCore
import DaylineRecurrence
import SwiftUI

/// The repeat part of the schedule picker (PROJECT.md §5.5): presets labelled with their summary for the current
/// day, or a custom rule (interval, unit, weekdays, monthly by date or by weekday). Shows the live summary and the
/// next three dates.
struct RepeatEditor: View {
    @Binding var draft: ScheduleDraft
    let today: LocalDay
    let calendar: Calendar

    /// Whether the custom controls are showing; a preset-shaped rule can still be edited as custom.
    @State private var isCustom = false

    private enum Choice: Hashable {
        case never
        case preset(RecurrencePreset)
        case custom
    }

    var body: some View {
        Group {
            Picker("Pattern", selection: choice) {
                Text("Never").tag(Choice.never)
                Divider()
                ForEach(RecurrencePreset.allCases.filter { $0 != .custom }, id: \.self) { preset in
                    Text(presetTitle(preset)).tag(Choice.preset(preset))
                }
                Divider()
                Text("Custom…").tag(Choice.custom)
            }
            .pickerStyle(.menu)

            if isCustom, let rule = draft.recurrence {
                customControls(rule)
            }

            if let rule = draft.recurrence {
                modeAndEnd(rule)
            }

            if draft.recurrence != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ScheduleText.repeatSummary(draft, calendar: calendar))
                        .font(.callout.weight(.medium))
                    if draft.recurrence?.mode == .fromCompletion {
                        Text("Counts from the day you complete it.").font(.caption).foregroundStyle(.secondary)
                    } else if let next = ScheduleText.upcoming(
                        draft.upcomingOccurrences(calendar: calendar), calendar: calendar)
                    {
                        Text(next).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .onAppear { isCustom = draft.preset(today: today) == .custom }
    }

    private var anchor: LocalDay { draft.dueDay ?? today }

    // MARK: - Repeat from / ends (D35)

    private enum EndKind: Hashable { case never, onDate, afterCount }

    @ViewBuilder
    private func modeAndEnd(_ rule: RecurrenceRule) -> some View {
        Picker("Repeat From", selection: modeBinding) {
            Text("Schedule").tag(RecurrenceRule.Mode.fromSchedule)
            Text("Completion").tag(RecurrenceRule.Mode.fromCompletion)
        }
        .pickerStyle(.segmented)
        Picker("Ends", selection: endKind) {
            Text("Never").tag(EndKind.never)
            Text("On Date").tag(EndKind.onDate)
            Text("After").tag(EndKind.afterCount)
        }
        switch rule.end {
        case .never:
            EmptyView()
        case .until:
            DatePicker(
                "End Date", selection: untilDate, in: (anchor.startDate(in: calendar))..., displayedComponents: .date)
        case .count(let left):
            Stepper(left == 1 ? "1 time" : "\(left) times", value: countBinding, in: 1...999)
        }
    }

    private func update(_ change: (inout RecurrenceRule) -> Void) {
        guard var rule = draft.recurrence else { return }
        change(&rule)
        draft.setRecurrence(rule, today: today, calendar: calendar)
    }

    private var modeBinding: Binding<RecurrenceRule.Mode> {
        Binding(get: { draft.recurrence?.mode ?? .fromSchedule }, set: { mode in update { $0.mode = mode } })
    }

    private var endKind: Binding<EndKind> {
        Binding(
            get: {
                switch draft.recurrence?.end ?? .never {
                case .never: .never
                case .until: .onDate
                case .count: .afterCount
                }
            },
            set: { kind in
                update { rule in
                    switch kind {
                    case .never: rule.end = .never
                    case .onDate: rule.end = .until(anchor.adding(months: 1))
                    case .afterCount: rule.end = .count(10)
                    }
                }
            })
    }

    private var untilDate: Binding<Date> {
        Binding(
            get: {
                if case .until(let day) = draft.recurrence?.end { return day.startDate(in: calendar) }
                return anchor.startDate(in: calendar)
            },
            set: { date in update { $0.end = .until(LocalDay(date, calendar: calendar)) } })
    }

    private var countBinding: Binding<Int> {
        Binding(
            get: {
                if case .count(let left) = draft.recurrence?.end { return left }
                return 1
            },
            set: { left in update { $0.end = .count(left) } })
    }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                if isCustom { return .custom }
                switch draft.preset(today: today) {
                case nil: return .never
                case .custom?: return .custom
                case let preset?: return .preset(preset)
                }
            },
            set: { choice in
                switch choice {
                case .never:
                    isCustom = false
                    draft.setRecurrence(nil, today: today, calendar: calendar)
                case .preset(let preset):
                    isCustom = false
                    draft.applyPreset(preset, today: today, calendar: calendar)
                case .custom:
                    isCustom = true
                    if draft.recurrence == nil { draft.applyPreset(.weekly, today: today, calendar: calendar) }
                }
            })
    }

    private func presetTitle(_ preset: RecurrencePreset) -> String {
        guard let rule = preset.rule(for: anchor) else { return "" }
        return RecurrenceFormatter.summary(for: rule, calendar: calendar)
    }

    /// Pattern edits keep "repeat from" and the end (D35).
    private func set(_ rule: RecurrenceRule) {
        var rule = rule
        if let current = draft.recurrence {
            rule.mode = current.mode
            rule.end = current.end
        }
        draft.setRecurrence(rule, today: today, calendar: calendar)
    }

    // MARK: - Custom

    @ViewBuilder
    private func customControls(_ rule: RecurrenceRule) -> some View {
        Stepper(
            value: Binding(
                get: { rule.interval }, set: { set(rule.with(frequency: rule.frequency, interval: $0, anchor: anchor)) }
            ), in: 1...99
        ) {
            Text("Every \(rule.interval) \(unitName(rule.frequency, count: rule.interval))")
                .monospacedDigit()
        }

        Picker(
            "Unit",
            selection: Binding(
                get: { rule.frequency }, set: { set(rule.with(frequency: $0, interval: rule.interval, anchor: anchor)) }
            )
        ) {
            ForEach(RecurrenceRule.Frequency.allCases, id: \.self) { frequency in
                Text(unitName(frequency, count: 2).localizedCapitalized).tag(frequency)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        switch rule.frequency {
        case .weekly:
            weekdayToggles(rule)
        case .monthly:
            monthlyControls(rule)
        case .daily, .yearly:
            EmptyView()
        }
    }

    private func weekdayToggles(_ rule: RecurrenceRule) -> some View {
        let selected = rule.weekdays ?? [Weekday(anchor)]
        return HStack(spacing: 4) {
            ForEach(CalendarMonth.weekdayColumns(firstWeekday: calendar.firstWeekday), id: \.self) { weekday in
                let isOn = selected.contains(weekday)
                Button {
                    var days = selected
                    if isOn { days.remove(weekday) } else { days.insert(weekday) }
                    guard !days.isEmpty else { return }  // a weekly rule needs at least one day
                    set(.weekly(on: days, every: rule.interval))
                } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[weekday.rawValue - 1])
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .background(
                            Circle().fill(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
                                .frame(width: 30, height: 30)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(RecurrenceFormatter.fullName(weekday))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func monthlyControls(_ rule: RecurrenceRule) -> some View {
        let pattern = rule.monthly ?? .dayOfMonth(anchor.day)
        let byWeekday: Bool = {
            if case .ordinalWeekday = pattern { return true }
            return false
        }()
        Picker(
            "Monthly",
            selection: Binding(
                get: { byWeekday },
                set: { useWeekday in
                    let new: RecurrenceRule.MonthlyPattern =
                        useWeekday
                        ? .ordinalWeekday(ordinal: RecurrencePreset.ordinal(of: anchor), weekday: Weekday(anchor))
                        : .dayOfMonth(anchor.day)
                    set(.monthly(new, every: rule.interval))
                })
        ) {
            Text("On Day").tag(false)
            Text("On Weekday").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        switch pattern {
        case .dayOfMonth(let day):
            Picker(
                "Day", selection: Binding(get: { day }, set: { set(.monthly(.dayOfMonth($0), every: rule.interval)) })
            ) {
                ForEach(1...31, id: \.self) { Text(RecurrenceFormatter.ordinalNumber($0)).tag($0) }
            }
        case .ordinalWeekday(let ordinal, let weekday):
            HStack {
                Picker(
                    "Which",
                    selection: Binding(
                        get: { ordinal },
                        set: { set(.monthly(.ordinalWeekday(ordinal: $0, weekday: weekday), every: rule.interval)) })
                ) {
                    ForEach([1, 2, 3, 4, -1], id: \.self) { Text(ordinalTitle($0)).tag($0) }
                }
                Picker(
                    "Weekday",
                    selection: Binding(
                        get: { weekday },
                        set: { set(.monthly(.ordinalWeekday(ordinal: ordinal, weekday: $0), every: rule.interval)) })
                ) {
                    ForEach(CalendarMonth.weekdayColumns(firstWeekday: calendar.firstWeekday), id: \.self) {
                        Text(RecurrenceFormatter.fullName($0)).tag($0)
                    }
                }
            }
            .labelsHidden()
        }
    }

    private func ordinalTitle(_ ordinal: Int) -> String {
        switch ordinal {
        case 1: String(localized: "First")
        case 2: String(localized: "Second")
        case 3: String(localized: "Third")
        case 4: String(localized: "Fourth")
        default: String(localized: "Last")
        }
    }

    private func unitName(_ frequency: RecurrenceRule.Frequency, count: Int) -> String {
        switch (frequency, count == 1) {
        case (.daily, true): String(localized: "day")
        case (.daily, false): String(localized: "days")
        case (.weekly, true): String(localized: "week")
        case (.weekly, false): String(localized: "weeks")
        case (.monthly, true): String(localized: "month")
        case (.monthly, false): String(localized: "months")
        case (.yearly, true): String(localized: "year")
        case (.yearly, false): String(localized: "years")
        }
    }
}
