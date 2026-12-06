import DaylineCore
import DaylineParsing
import DaylineRecurrence
import SwiftUI

/// The clean & simple scheduler (PROJECT.md §5.3): typed date, quick chips, month grid, time with duration, repeat
/// and reminders. Edits a `ScheduleDraft`; nothing is written until Done, so Cancel (or Esc, or swiping the sheet
/// away) leaves the tasks untouched.
struct SchedulePicker: View {
    let today: LocalDay
    let calendar: Calendar
    let parserContext: () -> ParserContext
    let onDone: (ScheduleDraft) -> Void
    let onCancel: () -> Void

    @State private var draft: ScheduleDraft
    @State private var month: CalendarMonth
    @State private var typed = ""
    @State private var isCustomDuration: Bool
    @State private var showsRepeat: Bool
    @State private var showsReminders: Bool

    init(
        original: ScheduleDraft, today: LocalDay, calendar: Calendar, parserContext: @escaping () -> ParserContext,
        onDone: @escaping (ScheduleDraft) -> Void, onCancel: @escaping () -> Void
    ) {
        self.today = today
        self.calendar = calendar
        self.parserContext = parserContext
        self.onDone = onDone
        self.onCancel = onCancel
        _draft = State(initialValue: original)
        _month = State(initialValue: CalendarMonth(containing: original.dueDay ?? today))
        _isCustomDuration = State(
            initialValue: original.durationMinutes.map { !ScheduleDraft.durationChoices.contains($0) } ?? false)
        _showsRepeat = State(initialValue: original.recurrence != nil)
        _showsReminders = State(initialValue: !original.reminderOffsets.isEmpty)
    }

    var body: some View {
        #if os(iOS)
            NavigationStack {
                form
                    .navigationTitle("Schedule")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                        ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
                    }
            }
        #else
            VStack(spacing: 0) {
                form
                Divider()
                HStack {
                    Text(ScheduleText.summary(draft, today: today, calendar: calendar))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Button("Done", action: done)
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)
            }
            .frame(width: 360, height: 640)
        #endif
    }

    private func done() { onDone(draft) }

    private var form: some View {
        ThemedForm {
            Section {
                typedDateField
                FlowLayout(spacing: 6) {
                    ForEach(QuickSchedule.allCases) { choice in chip(choice) }
                }
                .padding(.vertical, 2)
            }

            Section {
                MonthCalendarView(
                    selection: draft.dueDay, month: $month, today: today, calendar: calendar,
                    onSelect: { draft.setDay($0) }, onConfirm: done)
            }

            Section { timeRows }

            Section {
                DisclosureGroup(isExpanded: $showsRepeat) {
                    RepeatEditor(draft: $draft, today: today, calendar: calendar)
                } label: {
                    LabeledContent {
                        Text(ScheduleText.repeatSummary(draft, calendar: calendar)).lineLimit(1)
                    } label: {
                        Label("Repeat", systemImage: "repeat")
                    }
                }
                DisclosureGroup(isExpanded: $showsReminders) {
                    ForEach(ScheduleDraft.reminderChoices, id: \.self) { offset in
                        Toggle(ScheduleText.reminder(offset), isOn: reminderBinding(offset))
                    }
                    NotificationPermissionHint()
                } label: {
                    LabeledContent {
                        Text(ScheduleText.reminders(draft.reminderOffsets)).lineLimit(1)
                    } label: {
                        Label("Reminders", systemImage: "bell")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Typed date

    /// The typed text's interpretation against the current draft, recomputed as the user types.
    private var typedResult: (draft: ScheduleDraft, leftover: String)? {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return draft.applying(text: text, context: parserContext())
    }

    @ViewBuilder
    private var typedDateField: some View {
        TextField("Type a date…", text: $typed, prompt: Text("Type a date, e.g. “every other fri 3pm”"))
            .labelsHidden()
            .labelsHidden()
            .autocorrectionDisabled()
            #if os(iOS)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
            #endif
            .onSubmit(applyTyped)
        if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
            Group {
                if let result = typedResult {
                    let repeatText =
                        result.draft.recurrence == nil
                        ? "" : " · " + ScheduleText.repeatSummary(result.draft, calendar: calendar)
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ScheduleText.summary(result.draft, today: today, calendar: calendar) + repeatText)
                            if !result.leftover.isEmpty {
                                Text("Ignored: “\(result.leftover)”").foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "return")
                    }
                } else {
                    Label("Not a date", systemImage: "questionmark.circle").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
    }

    /// Return applies the typed schedule; Return on an empty field confirms the picker.
    private func applyTyped() {
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else {
            #if os(macOS)
                done()
            #endif
            return
        }
        guard let result = typedResult else { return }
        draft = result.draft
        if let day = draft.dueDay { month = CalendarMonth(containing: day) }
        if let minutes = draft.durationMinutes { isCustomDuration = !ScheduleDraft.durationChoices.contains(minutes) }
        if draft.recurrence != nil { showsRepeat = true }
        typed = ""
    }

    // MARK: - Chips

    @ViewBuilder
    private func chip(_ choice: QuickSchedule) -> some View {
        let day = choice.day(today: today, firstWeekday: calendar.firstWeekday)
        let isSelected = draft.dueDay == day
        SelectableChip(isSelected: isSelected) {
            draft.setDay(day)
            if let day { month = CalendarMonth(containing: day) }
        } label: {
            // Not a `Label`: inside a `Form` row it picks up the list's wide icon column.
            HStack(spacing: 4) {
                Image(systemName: choice.symbolName).imageScale(.small)
                Text(choice.title)
            }
        }
        .help(day.map { DueText.day($0, today: today, calendar: calendar) } ?? choice.title)
    }

    // MARK: - Time and duration

    @ViewBuilder
    private var timeRows: some View {
        Toggle(isOn: hasTime) { Label("Time", systemImage: "clock") }
        if draft.dueTime != nil {
            #if os(iOS)
                DatePicker("Time", selection: timeDate, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, maxHeight: 140)
                    .clipped()
            #else
                DatePicker("At", selection: timeDate, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.stepperField)
            #endif
            FlowLayout(spacing: 6) {
                ForEach(ScheduleDraft.timeChoices, id: \.self) { time in
                    SelectableChip(isSelected: draft.dueTime == time) {
                        draft.setTime(time, today: today)
                    } label: {
                        Text(DueText.time(time, on: draft.dueDay ?? today, calendar: calendar))
                    }
                }
            }
            LabeledContent("Duration") {
                HStack(spacing: 6) {
                    ForEach(ScheduleDraft.durationChoices, id: \.self) { minutes in
                        SelectableChip(isSelected: !isCustomDuration && draft.durationMinutes == minutes) {
                            isCustomDuration = false
                            draft.setDuration(draft.durationMinutes == minutes ? nil : minutes)
                        } label: {
                            Text(ScheduleText.duration(minutes))
                        }
                    }
                    SelectableChip(isSelected: isCustomDuration) {
                        isCustomDuration.toggle()
                        if isCustomDuration, draft.durationMinutes == nil { draft.setDuration(45) }
                    } label: {
                        Text("Custom")
                    }
                }
            }
            if isCustomDuration {
                Stepper(value: durationBinding, in: ScheduleDraft.durationRange, step: 5) {
                    Text(ScheduleText.duration(draft.durationMinutes ?? 45)).monospacedDigit()
                }
            }
        }
    }

    private var hasTime: Binding<Bool> {
        Binding(
            get: { draft.dueTime != nil },
            set: { on in
                draft.setTime(on ? ScheduleDraft.defaultTime : nil, today: today)
                if !on { isCustomDuration = false }
                if let day = draft.dueDay { month = CalendarMonth(containing: day) }
            })
    }

    private var timeDate: Binding<Date> {
        Binding(
            get: {
                (draft.dueDay ?? today).date(at: draft.dueTime ?? ScheduleDraft.defaultTime, in: calendar)
            },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                draft.setTime(TimeOfDay(hour: parts.hour ?? 9, minute: parts.minute ?? 0), today: today)
            })
    }

    private var durationBinding: Binding<Int> {
        Binding(get: { draft.durationMinutes ?? 45 }, set: { draft.setDuration($0) })
    }

    private func reminderBinding(_ offset: Int) -> Binding<Bool> {
        Binding(
            get: { draft.reminderOffsets.contains(offset) },
            set: { _ in
                draft.toggleReminder(offset, today: today)
                if let day = draft.dueDay { month = CalendarMonth(containing: day) }
            })
    }
}

/// A small capsule button that's filled when selected.
/// Sized to its content, so a `Form` row's layout can't stretch or squeeze it.
private struct SelectableChip<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Content

    var body: some View {
        Group {
            if isSelected {
                Button(action: action, label: label)
                    .buttonStyle(.borderedProminent)
                    .accessibilityAddTraits(.isSelected)
            } else {
                Button(action: action, label: label)
                    .buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .fixedSize()
    }
}

// MARK: - Presentation

/// Loads the tasks' schedule, shows the picker, and commits through `AppServices`.
struct ScheduleEditor: View {
    let taskIDs: Set<UUID>
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let original = services.scheduleDraft(for: taskIDs)
        SchedulePicker(
            original: original, today: appState.today, calendar: appState.calendar,
            parserContext: { appState.parserContext() },
            onDone: { draft in
                services.applySchedule(draft, editedFrom: original, to: taskIDs)
                dismiss()
            },
            onCancel: { dismiss() })
    }
}

extension View {
    /// A popover on macOS, a sheet with medium and large detents on iOS.
    func schedulePicker(isPresented: Binding<Bool>, taskIDs: Set<UUID>, arrowEdge: Edge = .top) -> some View {
        #if os(macOS)
            popover(isPresented: isPresented, arrowEdge: arrowEdge) { ScheduleEditor(taskIDs: taskIDs) }
        #else
            sheet(isPresented: isPresented) {
                ScheduleEditor(taskIDs: taskIDs).presentationDetents([.medium, .large]).sheetGrabber()
            }
        #endif
    }

    /// Presents the picker for a `ScheduleRequest`: a sheet on iOS, a popover on macOS.
    func schedulePicker(request: Binding<ScheduleRequest?>, arrowEdge: Edge = .top) -> some View {
        #if os(macOS)
            popover(item: request, arrowEdge: arrowEdge) { ScheduleEditor(taskIDs: $0.taskIDs) }
        #else
            sheet(item: request) {
                ScheduleEditor(taskIDs: $0.taskIDs).presentationDetents([.medium, .large]).sheetGrabber()
            }
        #endif
    }
}

#Preview {
    var calendar = Calendar.autoupdatingCurrent
    calendar.firstWeekday = 2
    let today = LocalDay(Date(), calendar: calendar)
    return SchedulePicker(
        original: ScheduleDraft(dueDay: today, dueTime: TimeOfDay(hour: 15), durationMinutes: 60, recurrence: .daily),
        today: today, calendar: calendar,
        parserContext: { ParserContext(now: Date(), calendar: calendar) }, onDone: { _ in }, onCancel: {})
}
