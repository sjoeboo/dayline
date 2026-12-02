import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// The agenda's Unscheduled tray (§5.7): open tasks without a date, as chips to drag onto a day, a time slot or a
/// free gap. Collapsed to a one-line bar by default.
struct UnscheduledTray: View {
    @Binding var isExpanded: Bool
    @Query(TaskQueries.unscheduled()) private var tasks: [TodoTask]

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "tray").foregroundStyle(.tint)
                    Text("Unscheduled")
                    Text("\(tasks.count)").foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(isExpanded ? .degrees(180) : .zero)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides undated tasks" : "Shows undated tasks to drag into the agenda")

            if isExpanded {
                if tasks.isEmpty {
                    Text("Every open task has a date.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 12)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(tasks) { TrayChip(task: $0) }
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(height: 40)
                    Text("Drag onto a day, a time or free time. Hold at an edge to change weeks.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct TrayChip: View {
    let task: TodoTask
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color(dayline: task.list?.colorHex) ?? Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
            Text(task.title).lineLimit(1)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.fill.tertiary, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { appState.selectedTaskID = task.id }
        .draggable(TaskDrag.payload(task.id)) {
            Text(task.title)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
        }
        .accessibilityHint("Drag onto the agenda to schedule")
    }
}

/// A strip at the agenda's edge: hold a dragged task over it to page to the previous or next range.
struct AgendaEdgePocket: View {
    let forward: Bool
    let onPage: () -> Void
    @State private var isTargeted = false

    var body: some View {
        ZStack {
            if isTargeted {
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.35), .clear], startPoint: forward ? .trailing : .leading,
                    endPoint: forward ? .leading : .trailing)
                Image(systemName: forward ? "chevron.right" : "chevron.left")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.tint)
            }
        }
        .frame(width: 32)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { _, _ in
            false
        } isTargeted: {
            isTargeted = $0
        }
        // Page after a short hover, and again every second while it stays there.
        .task(id: isTargeted) {
            guard isTargeted else { return }
            try? await Task.sleep(for: .milliseconds(600))
            while !Task.isCancelled, isTargeted {
                onPage()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .accessibilityHidden(true)
    }
}
