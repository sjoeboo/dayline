import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// "Yesterday's unfinished tasks" (PROJECT.md §5.6, D11): one choice per overdue task, defaulting to the setting
/// (Today unless changed). Reschedule applies them; Not now waits until the next logical day.
struct RolloverSheet: View {
    let taskIDs: [UUID]

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @State private var choices: [UUID: RolloverAction] = [:]
    @State private var pickingDateFor: UUID?

    var body: some View {
        let tasks = services.tasks(withIDs: Set(taskIDs)).sorted {
            ($0.dueDay ?? "", $0.sortOrder) < ($1.dueDay ?? "", $1.sortOrder)
        }
        NavigationStack {
            List {
                Section {
                    ForEach(tasks) { task in
                        RolloverRow(
                            task: task, choice: choice(for: task.id), today: appState.today,
                            calendar: appState.calendar,
                            onChoose: { choices[task.id] = $0 }, onPickDate: { pickingDateFor = task.id })
                    }
                } header: {
                    Text(header(count: tasks.count))
                } footer: {
                    Text("Rescheduled tasks keep their time, and their subtasks are unchecked.")
                }
                .themedRowBackground()
            }
            .themedBackground()
            .navigationTitle("Good Morning")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now") { services.finishRollover() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Reschedule") {
                        services.applyRollover(
                            Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, choice(for: $0.id)) }))
                    }
                    .buttonStyle(.borderedProminent)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Menu("Set All To", systemImage: "rectangle.stack") {
                        ForEach(RolloverRow.menuChoices, id: \.self) { action in
                            Button(RolloverRow.title(action, today: appState.today, calendar: appState.calendar)) {
                                for task in tasks { choices[task.id] = action }
                            }
                        }
                    }
                }
            }
            .sheet(item: datePickerTarget) { target in
                DayOnlyPicker(
                    initial: (choices[target.id]?.day) ?? appState.today, today: appState.today,
                    calendar: appState.calendar
                ) { day in
                    if let day { choices[target.id] = .date(day) }
                    pickingDateFor = nil
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 460, minHeight: 420)
        #else
            // Half height for a few tasks (a full-screen sheet for one task was a lot); full height for more.
            .presentationDetents(taskIDs.count <= 3 ? [.medium, .large] : [.large]).sheetGrabber()
        #endif
        .interactiveDismissDisabled()
    }

    private func choice(for id: UUID) -> RolloverAction {
        choices[id] ?? settings.settings.rolloverDefault.action
    }

    private func header(count: Int) -> String {
        count == 1
            ? String(localized: "Yesterday's unfinished task")
            : String(localized: "Yesterday's unfinished tasks (\(count))")
    }

    private struct Target: Identifiable { let id: UUID }

    private var datePickerTarget: Binding<Target?> {
        Binding(get: { pickingDateFor.map(Target.init) }, set: { pickingDateFor = $0?.id })
    }
}

private struct RolloverRow: View {
    let task: TodoTask
    let choice: RolloverAction
    let today: LocalDay
    let calendar: Calendar
    let onChoose: (RolloverAction) -> Void
    let onPickDate: () -> Void

    static let menuChoices: [RolloverAction] = [.today, .tomorrow, .removeDate, .leave]

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                HStack(spacing: 6) {
                    if let day = task.dueLocalDay {
                        Text(DueText.day(day, today: today, calendar: calendar)).foregroundStyle(Color.danger)
                    }
                    if task.isRepeating { Image(systemName: "repeat").accessibilityLabel("Repeats") }
                    if let list = task.list { Text(NameIcon.split(list.name).title) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                ForEach(Self.menuChoices, id: \.self) { action in
                    Button {
                        onChoose(action)
                    } label: {
                        if action == choice {
                            Label(Self.title(action, today: today, calendar: calendar), systemImage: "checkmark")
                        } else {
                            Text(Self.title(action, today: today, calendar: calendar))
                        }
                    }
                }
                Divider()
                Button("Pick Date…", systemImage: "calendar", action: onPickDate)
            } label: {
                Text(Self.title(choice, today: today, calendar: calendar))
                    .font(.callout.weight(.medium))
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    static func title(_ action: RolloverAction, today: LocalDay, calendar: Calendar) -> String {
        switch action {
        case .today: String(localized: "Today")
        case .tomorrow: String(localized: "Tomorrow")
        case .date(let day): DueText.day(day, today: today, calendar: calendar)
        case .removeDate: String(localized: "No Date")
        case .leave: String(localized: "Leave As Is")
        }
    }
}

/// A day-only picker for "Pick Date…": the month grid from the schedule picker, nothing else.
private struct DayOnlyPicker: View {
    let initial: LocalDay
    let today: LocalDay
    let calendar: Calendar
    let onDone: (LocalDay?) -> Void
    @State private var day: LocalDay
    @State private var month: CalendarMonth

    init(initial: LocalDay, today: LocalDay, calendar: Calendar, onDone: @escaping (LocalDay?) -> Void) {
        self.initial = initial
        self.today = today
        self.calendar = calendar
        self.onDone = onDone
        _day = State(initialValue: initial)
        _month = State(initialValue: CalendarMonth(containing: initial))
    }

    var body: some View {
        NavigationStack {
            MonthCalendarView(
                selection: day, month: $month, today: today, calendar: calendar, onSelect: { day = $0 },
                onConfirm: { onDone(day) }
            )
            .padding()
            .navigationTitle("Pick Date")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onDone(nil) } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { onDone(day) } }
            }
        }
        #if os(macOS)
            .frame(width: 340, height: 380)
        #else
            .presentationDetents([.medium]).sheetGrabber()
        #endif
    }
}

extension RolloverAction {
    var day: LocalDay? {
        if case .date(let day) = self { return day }
        return nil
    }
}
