import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// A task or event on the agenda. Tasks: checkbox and a list-color edge. Events: calendar-color fill (dimmed when
/// dismissed), with Dismiss / Show Again and Open in Calendar in the context menu.
struct AgendaChip: View {
    let item: AgendaItem
    var compact: Bool

    @Environment(AppServices.self) private var services
    @Environment(AppState.self) private var appState
    @Environment(CalendarService.self) private var calendars
    @State private var showsEvent = false

    var body: some View {
        switch item.kind {
        case .task(let task): taskChip(task)
        case .event(let event, let dismissed): eventChip(event, dismissed: dismissed)
        }
    }

    private func taskChip(_ task: AgendaTask) -> some View {
        let tint = Color(dayline: task.listColorHex) ?? .accentColor
        return HStack(alignment: .top, spacing: 4) {
            Button {
                services.toggleCompletion([task.id])
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.isCompleted ? Color.secondary : task.priority.color)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isCompleted ? "Mark Incomplete" : "Complete")
            VStack(alignment: .leading, spacing: 0) {
                Text(task.title).lineLimit(compact ? 1 : 3).strikethrough(task.isCompleted)
                if !compact, let start = item.startMinute {
                    Text(timeText(start)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if task.isRepeating, !compact {
                Image(systemName: "repeat").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
        .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .opacity(task.isCompleted ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { appState.selectedTaskID = task.id }
        .draggable(TaskDrag.payload(task.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(taskLabel(task))
        .accessibilityAddTraits(task.isCompleted ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Opens the task")
        .accessibilityAction(named: task.isCompleted ? "Mark Incomplete" : "Complete") {
            services.toggleCompletion([task.id])
        }
    }

    private func eventChip(_ event: AgendaEvent, dismissed: Bool) -> some View {
        let tint = Color(hex: event.colorHex) ?? .gray
        return VStack(alignment: .leading, spacing: 0) {
            Text(event.title).lineLimit(compact ? 1 : 3).strikethrough(dismissed)
            if !compact, let start = item.startMinute {
                Text(timeText(start)).font(.caption2).opacity(0.8)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(tint.opacity(dismissed ? 0.12 : 0.28), in: RoundedRectangle(cornerRadius: 5))
        .opacity(dismissed ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture { showsEvent = true }
        .contextMenu {
            if dismissed {
                Button("Show in Dayline Again", systemImage: "eye") { services.undismiss(event) }
            } else {
                Button("Dismiss in Dayline", systemImage: "eye.slash") { services.dismiss(event) }
            }
            Button("Open in Calendar", systemImage: "calendar") { calendars.openInCalendar(event) }
        }
        .sheet(isPresented: $showsEvent) { EventDetailView(event: event) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(eventLabel(event, dismissed: dismissed))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: dismissed ? "Show in Dayline Again" : "Dismiss in Dayline") {
            dismissed ? services.undismiss(event) : services.dismiss(event)
        }
        .accessibilityAction(named: "Open in Calendar") { calendars.openInCalendar(event) }
    }

    /// "Task, Write report, 9:00 AM, repeats, completed": time and type even where the chip is too small to show them.
    private func taskLabel(_ task: AgendaTask) -> String {
        var parts = [String(localized: "Task"), task.title, whenText]
        if task.isRepeating { parts.append(String(localized: "repeats")) }
        if task.isCompleted { parts.append(String(localized: "completed")) }
        return parts.joined(separator: ", ")
    }

    private func eventLabel(_ event: AgendaEvent, dismissed: Bool) -> String {
        var parts = [String(localized: "Calendar event"), event.title, whenText]
        if dismissed { parts.append(String(localized: "dismissed")) }
        return parts.joined(separator: ", ")
    }

    private var whenText: String {
        guard let start = item.startMinute else { return String(localized: "all day") }
        return timeText(start)
    }

    private func timeText(_ minute: Int) -> String {
        guard let time = TimeOfDay(minutes: minute) else { return "" }
        return DueText.time(time, on: item.day, calendar: appState.calendar)
    }
}
