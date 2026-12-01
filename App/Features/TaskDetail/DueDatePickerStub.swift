import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// A minimal date/time picker. Prompt 07 replaces it with the full picker (chips, grid, duration, repeat).
struct DueDatePickerStub: View {
    let task: TodoTask
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ForEach(QuickSchedule.allCases) { choice in
                    Button(choice.title) {
                        services.schedule([task.id], choice)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            DatePicker("Date", selection: day, displayedComponents: .date)
                .datePickerStyle(.graphical)
            Toggle("Time", isOn: hasTime)
            if task.dueTime != nil {
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
            }
        }
        .padding()
        .frame(minWidth: 320)
        .presentationDetents([.medium, .large])
    }

    private var calendar: Calendar { appState.calendar }

    private var day: Binding<Date> {
        Binding(
            get: { (task.dueLocalDay ?? appState.today).startDate(in: calendar) },
            set: { date in
                services.perform("Set date") {
                    try services.tasks.update(task) { $0.dueLocalDay = LocalDay(date, calendar: calendar) }
                }
            })
    }

    private var hasTime: Binding<Bool> {
        Binding(
            get: { task.dueTime != nil },
            set: { on in
                services.perform("Toggle time") {
                    try services.tasks.update(task) { task in
                        if on {
                            if task.dueLocalDay == nil { task.dueLocalDay = appState.today }
                            task.dueTime = TimeOfDay(hour: 9)
                        } else {
                            task.dueTime = nil
                            task.durationMinutes = nil
                        }
                    }
                }
            })
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                let day = task.dueLocalDay ?? appState.today
                return day.date(at: task.dueTime ?? TimeOfDay(hour: 9)!, in: calendar)
            },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                services.perform("Set time") {
                    try services.tasks.update(task) {
                        $0.dueTime = TimeOfDay(hour: parts.hour ?? 9, minute: parts.minute ?? 0)
                    }
                }
            })
    }
}
