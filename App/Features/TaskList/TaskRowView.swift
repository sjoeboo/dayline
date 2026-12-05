import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// A task row (PROJECT.md §5.2): priority-tinted checkbox, title, a compact metadata line, and the priority glyph.
struct TaskRowView: View {
    let task: TodoTask
    let today: LocalDay
    /// The list being shown, so the row doesn't repeat its own list name.
    let contextListID: UUID?
    /// The day the row's section header already shows (Today, an Upcoming day), so the row shows only the time.
    var contextDay: LocalDay?
    /// Today sizes a timed task's card by its duration (D47), so a long block looks long.
    var sizesByDuration = false

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SettingsStore.self) private var settings
    /// Shows the completed look briefly before the write, since completed tasks then leave the list.
    @State private var isCompleting = false

    private var metadata: TaskRowMetadata {
        TaskRowMetadata(task: task, today: today, contextListID: contextListID, contextDay: contextDay)
    }
    private var looksCompleted: Bool { task.isCompleted || isCompleting }

    /// The list's colour as a bar on the row's leading edge (setting "Show list color in rows"). None in the list's
    /// own view (`metadata` leaves the list out there), for tasks without a list, or for uncoloured lists; the space
    /// is kept so rows line up either way.
    private var showsColorEdge: Bool { settings.settings.showListColorInRows }
    private var edgeColor: Color? { Color(dayline: metadata.listColorHex) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            CompletionCheckbox(isCompleted: looksCompleted, priority: task.priorityLevel, action: toggle)
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .strikethrough(looksCompleted)
                    .foregroundStyle(looksCompleted ? .secondary : .primary)
                if !metadata.isEmpty {
                    MetadataLine(
                        metadata: metadata, today: today, calendar: appState.calendar,
                        isSelected: appState.selectedTaskIDs.contains(task.id) || appState.selectedTaskID == task.id,
                        onScheduleTap: schedule)
                }
            }
            .opacity(isCompleting ? 0.5 : 1)
            Spacer(minLength: 0)
            // The glyph as well as the ring's colour, so priority never relies on colour alone.
            if task.priorityLevel != .none, !looksCompleted {
                Image(systemName: task.priorityLevel.symbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(task.priorityLevel.color)
                    .accessibilityHidden(true)
            }
        }
        .font(settings.settings.compactRows ? .callout : .body)
        .padding(.bottom, sizesByDuration ? TaskCardMetrics.extraHeight(durationMinutes: metadata.durationMinutes) : 0)
        .padding(.leading, showsColorEdge ? 12 : 0)
        .background(alignment: .leading) {
            if showsColorEdge, let edgeColor {
                Capsule()
                    .fill(edgeColor.opacity(looksCompleted ? 0.35 : 1))
                    .frame(width: 4)
                    .padding(.vertical, 2)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(task.isCompleted ? .isSelected : [])
        .accessibilityAction(named: task.isCompleted ? "Mark Incomplete" : "Complete", toggle)
        .accessibilityAction(named: "Schedule", schedule)
        .accessibilityAction(named: "Delete") { services.delete([task.id]) }
    }

    /// Opens the schedule picker for this task (a sheet on iOS, a popover on the row on Mac).
    private func schedule() {
        appState.scheduleRequest = ScheduleRequest(taskIDs: [task.id])
    }

    private func toggle() {
        // A second tap while the completing animation runs would queue a second toggle.
        guard !isCompleting else { return }
        guard !task.isCompleted, !reduceMotion else {
            services.toggleCompletion([task.id])
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { isCompleting = true }
        let id = task.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            services.toggleCompletion([id])
            isCompleting = false
        }
    }

    private var accessibilityLabel: String {
        var parts = [task.title]
        if task.isCompleted { parts.append(String(localized: "completed")) }
        if task.priorityLevel != .none { parts.append(String(localized: "\(task.priorityLevel.label) priority")) }
        if let day = metadata.dueDay {
            var due = DueText.day(day, today: today, calendar: appState.calendar)
            if let time = metadata.dueTime { due += ", " + DueText.time(time, on: day, calendar: appState.calendar) }
            parts.append(metadata.dueState == .overdue ? String(localized: "overdue, \(due)") : due)
        }
        if metadata.isRepeating { parts.append(String(localized: "repeats")) }
        if let list = metadata.listName { parts.append(String(localized: "in \(list)")) }
        if !metadata.tagNames.isEmpty { parts.append(metadata.tagNames.map { "@\($0)" }.joined(separator: " ")) }
        if let progress = metadata.subtasks {
            parts.append(String(localized: "\(progress.done) of \(progress.total) subtasks"))
        }
        if metadata.hasNotes { parts.append(String(localized: "has notes")) }
        return parts.joined(separator: ", ")
    }
}

/// Circular checkbox; the ring takes the priority color.
struct CompletionCheckbox: View {
    let isCompleted: Bool
    let priority: Priority
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isCompleted ? Color.secondary : priority.color)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCompleted ? "Mark Incomplete" : "Complete")
    }
}

private struct MetadataLine: View {
    let metadata: TaskRowMetadata
    let today: LocalDay
    let calendar: Calendar
    /// A selected row sits on the accent colour, so the accent-coloured "today" date would vanish into it.
    var isSelected = false
    /// Tapping the date opens the schedule picker, without opening the task first.
    var onScheduleTap: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One line normally; at accessibility text sizes the parts wrap instead of each truncating to "…".
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(FlowLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
    }

    var body: some View {
        layout {
            if metadata.showsDue, let day = metadata.dueDay {
                // A plain button: inside a List row it takes only its own taps, so the rest of the row still
                // selects the task.
                Button {
                    onScheduleTap?()
                } label: {
                    if let dueColor {
                        Text(dueText(day)).foregroundStyle(dueColor)
                    } else {
                        Text(dueText(day))
                    }
                }
                .buttonStyle(.plain)
                .disabled(onScheduleTap == nil)
                .help("Schedule…")
            }
            if metadata.isRepeating {
                Image(systemName: "repeat").accessibilityHidden(true)
            }
            // The list's colour is the row's leading bar, so the name goes without a dot.
            if let list = metadata.listName {
                Text(list)
            }
            ForEach(Array(zip(metadata.tagNames, metadata.tagColors)), id: \.0) { name, color in
                TagChip(name: name, colorHex: color)
            }
            if let progress = metadata.subtasks {
                HStack(spacing: 2) {
                    Image(systemName: "checklist").accessibilityHidden(true)
                    Text(progress.text)
                }
            }
            if metadata.hasNotes {
                Image(systemName: "note.text").accessibilityHidden(true)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
    }

    private func dueText(_ day: LocalDay) -> String {
        if metadata.hidesDueDay, let time = metadata.dueTime { return timeText(time, on: day) }
        let text = DueText.day(day, today: today, calendar: calendar)
        guard let time = metadata.dueTime else { return text }
        return "\(text), \(timeText(time, on: day))"
    }

    /// "10:00–10:45 AM" for a timed task with a duration (D47); "11:00 PM · 2h" when it runs past midnight.
    private func timeText(_ time: TimeOfDay, on day: LocalDay) -> String {
        if let end = metadata.endTime { return DueText.timeRange(time, end, on: day, calendar: calendar) }
        let start = DueText.time(time, on: day, calendar: calendar)
        guard let minutes = metadata.durationMinutes else { return start }
        return "\(start) · \(DayTimeline.durationText(minutes: minutes))"
    }

    /// Nil keeps the line's own secondary style. (Setting `.secondary` again here would nest it, a level fainter
    /// than the list name and tags beside it.)
    private var dueColor: AnyShapeStyle? {
        // Under its own day's header the time is plain detail; the header carries "today".
        if metadata.hidesDueDay { return nil }
        return switch metadata.dueState {
        case .overdue: AnyShapeStyle(.red)
        case .today: isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint)
        default: nil
        }
    }
}
