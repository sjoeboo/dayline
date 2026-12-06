import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// Agenda → Timeline: one day as a vertical line. Each timed task or event is a node as tall as its duration, free
/// time between them is labelled (tap it to add a task there), a marker shows now, all-day events sit on top and dated
/// tasks without a time are under "Anytime". The ordering is `DayTimeline` (package, tested).
struct TimelineDayView: View {
    let day: AgendaDay?

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services

    var body: some View {
        if let day {
            // Re-evaluates each minute so the now marker moves.
            TimelineView(.everyMinute) { _ in
                content(for: day, timeline: DayTimeline(day, nowMinute: nowMinute(on: day.day)))
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func content(for day: AgendaDay, timeline: DayTimeline) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !timeline.allDay.isEmpty {
                        section("All Day") {
                            ForEach(timeline.allDay) { TimelineItemRow(item: $0, isAllDay: true) }
                        }
                    }
                    if timeline.entries.contains(where: { if case .item = $0 { true } else { false } }) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(timeline.entries) { entry in
                                row(entry, on: day.day).id(entry.id)
                            }
                        }
                        // One continuous line behind every node, from the first entry to the last.
                        .background(alignment: .topLeading) {
                            TimelineSpine()
                                .frame(width: TimelineMetrics.nodeWidth)
                                .padding(.leading, TimelineMetrics.timeWidth + 12)
                                .padding(.vertical, 12)
                        }
                    } else {
                        emptyDay(day.day)
                    }
                    // Also a drop target: a task dropped here gets this day, with no time.
                    section("Anytime") {
                        if timeline.anytime.isEmpty {
                            Text("Drop a task here to do it sometime this day.")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                        ForEach(timeline.anytime) { TimelineItemRow(item: $0, isAllDay: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { payloads, _ in
                        let ids = payloads.compactMap(TaskDrag.taskID)
                        for id in ids {
                            guard let task = services.task(withID: id) else { continue }
                            services.place(task, on: day.day, minute: nil, durationMinutes: task.durationMinutes)
                        }
                        return !ids.isEmpty
                    }
                    addButton(day.day)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
            }
            .onAppear {
                if timeline.entries.contains(where: { $0.id == "now" }) {
                    proxy.scrollTo("now", anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: DayTimeline.Entry, on day: LocalDay) -> some View {
        switch entry {
        case .item(let item): TimelineItemRow(item: item, isAllDay: false)
        case .gap(let start, let end): gapRow(start: start, end: end, on: day)
        case .now(let minute): nowRow(minute, on: day)
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.vertical, 10)
    }

    /// Free time: a dotted stretch of the line, taller for longer gaps (within limits), that adds a task when tapped.
    private func gapRow(start: Int, end: Int, on day: LocalDay) -> some View {
        Button {
            appState.presentQuickAdd(placement: NewTaskPlacement(dueDay: day, dueMinute: start))
        } label: {
            HStack(spacing: 12) {
                Color.clear.frame(width: TimelineMetrics.timeWidth)
                Color.clear.frame(width: TimelineMetrics.nodeWidth)
                Label("\(DayTimeline.durationText(minutes: end - start)) free", systemImage: "plus.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(height: min(max(CGFloat(end - start) * 0.35, 36), 90))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Drop a task here (e.g. from Anytime) to schedule it at the start of this free time.
        .dropDestination(for: String.self) { items, _ in
            let ids = items.compactMap(TaskDrag.taskID)
            for id in ids {
                guard let model = services.task(withID: id) else { continue }
                services.place(model, on: day, minute: start, durationMinutes: model.durationMinutes)
            }
            return !ids.isEmpty
        }
        .accessibilityLabel("\(DayTimeline.durationText(minutes: end - start)) free, from \(timeText(start, on: day))")
        .accessibilityHint("Adds a task at this time")
    }

    private func nowRow(_ minute: Int, on day: LocalDay) -> some View {
        HStack(spacing: 12) {
            Text(timeText(minute, on: day))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.danger)
                .frame(width: TimelineMetrics.timeWidth, alignment: .trailing)
            Circle().fill(Color.danger).frame(width: 10, height: 10).frame(width: TimelineMetrics.nodeWidth)
            Rectangle().fill(Color.danger).frame(height: 1.5)
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now, \(timeText(minute, on: day))")
    }

    private func emptyDay(_ day: LocalDay) -> some View {
        ContentUnavailableView(
            "Nothing Scheduled", systemImage: "timeline.selection",
            description: Text("Timed tasks and events for this day appear on the timeline.")
        )
        .padding(.vertical, 24)
    }

    private func addButton(_ day: LocalDay) -> some View {
        Button("Add Task", systemImage: "plus") {
            appState.presentQuickAdd(placement: NewTaskPlacement(dueDay: day))
        }
        .padding(.top, 16)
    }

    private func nowMinute(on day: LocalDay) -> Int? {
        let now = appState.now()
        guard LocalDay(now, calendar: appState.calendar) == day else { return nil }
        let parts = appState.calendar.dateComponents([.hour, .minute], from: now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func timeText(_ minute: Int, on day: LocalDay) -> String {
        TimeOfDay(minutes: minute).map { DueText.time($0, on: day, calendar: appState.calendar) } ?? ""
    }
}

/// Lets an Anytime task be dragged onto a free gap.
private struct AnytimeDrag: ViewModifier {
    let task: AgendaTask?

    func body(content: Content) -> some View {
        if let task {
            content.draggable(TaskDrag.payload(task.id))
        } else {
            content
        }
    }
}

enum TimelineMetrics {
    static let timeWidth: CGFloat = 64
    static let nodeWidth: CGFloat = 40
    /// Points per minute of duration, within `minNode…maxNode`.
    static let pointsPerMinute: CGFloat = 1.1
    static let minNode: CGFloat = 40
    static let maxNode: CGFloat = 220
    /// The bottom band of a node where a long-press drag resizes instead of moving.
    static let gripHeight: CGFloat = 18
}

/// The vertical line that runs through the node column.
struct TimelineSpine: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: proxy.size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: proxy.size.width / 2, y: proxy.size.height))
            }
            .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// A task or event on the timeline: start time, a capsule node sized by duration, title and details.
private struct TimelineItemRow: View {
    let item: AgendaItem
    let isAllDay: Bool

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(CalendarService.self) private var calendars
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsEvent = false
    /// Live drag state: points moved (move) and points the bottom edge moved (resize).
    @State private var moveY: CGFloat = 0
    @State private var isMoving = false
    @State private var resizeY: CGFloat = 0
    @State private var dragMode: DragMode?
    /// The node's on-screen frame, to tell where a drag started (drags are measured on screen, since the row moves
    /// with the finger and would otherwise eat into its own translation).
    @State private var nodeFrame: CGRect = .zero

    /// Open timed tasks can be moved and resized on the timeline.
    private var draggableTask: AgendaTask? {
        guard !isAllDay, item.startMinute != nil, case .task(let task) = item.kind, !task.isCompleted else {
            return nil
        }
        return task
    }

    /// Start and duration as they'd be if the current drag ended now.
    private var previewStart: Int? {
        guard let start = item.startMinute else { return nil }
        guard isMoving else { return start }
        return AgendaGeometry.moved(start: start, byMinutes: AgendaGeometry.steppedMinutes(forDrag: moveY))
    }

    private var previewDuration: Int? {
        guard let start = item.startMinute else { return nil }
        let base = duration ?? 30
        guard resizeY != 0 else { return duration }
        return AgendaGeometry.resized(
            start: start, duration: base, byMinutes: AgendaGeometry.steppedMinutes(forDrag: resizeY))
    }

    private var duration: Int? {
        guard let start = item.startMinute, let end = item.endMinute, end > start else { return nil }
        return end - start
    }

    private var nodeHeight: CGFloat {
        guard let duration = previewDuration ?? duration else { return TimelineMetrics.minNode }
        return min(
            max(CGFloat(duration) * TimelineMetrics.pointsPerMinute, TimelineMetrics.minNode), TimelineMetrics.maxNode)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !isAllDay {
                Text(previewStart.map { timeText($0) } ?? "")
                    .font(.caption.monospacedDigit().weight(isMoving ? .semibold : .regular))
                    .foregroundStyle(isMoving ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: TimelineMetrics.timeWidth, alignment: .trailing)
                    .padding(.top, 12)
            }
            node
            // Tapping or long-pressing the text opens the task or its menu; the node has its own gestures.
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body)
                    .strikethrough(isDone)
                    .foregroundStyle(isDone || isDismissed ? .secondary : .primary)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.top, isAllDay ? 2 : 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .contextMenu { menu }
        }
        .padding(.vertical, isAllDay ? 2 : 0)
        .offset(y: isMoving ? moveY : 0)
        .scaleEffect(isMoving ? 1.02 : 1, anchor: .leading)
        .shadow(color: .black.opacity(isMoving ? 0.25 : 0), radius: 8, y: 4)
        .zIndex(isMoving || resizeY != 0 ? 1 : 0)
        .modifier(AnytimeDrag(task: isAllDay ? anytimeTask : nil))
        .sheet(isPresented: $showsEvent) {
            if case .event(let event, _) = item.kind { EventDetailView(event: event) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityActions { menuActions }
    }

    // MARK: - Node

    @ViewBuilder
    private var node: some View {
        let shape = RoundedRectangle(cornerRadius: TimelineMetrics.nodeWidth / 2, style: .continuous)
        let height = isAllDay ? 32 : nodeHeight
        let width: CGFloat = isAllDay ? 32 : TimelineMetrics.nodeWidth
        switch item.kind {
        case .task(let task):
            ZStack(alignment: .top) {
                shape.fill(tint.opacity(task.isCompleted ? 0.25 : 1))
                Image(systemName: task.isCompleted ? "checkmark" : "circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.top, (min(height, width) - 20) / 2)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .frame(width: width, height: height)
            .overlay(alignment: .bottom) {
                if draggableTask != nil { resizeGrip }
            }
            .contentShape(shape)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: { frame in
                if dragMode == nil { nodeFrame = frame }
            }
            // Tap: complete. Long-press, then drag: move, or resize from the bottom grip (15-minute steps).
            .onTapGesture { services.toggleCompletion([task.id]) }
            .gesture(moveGesture, isEnabled: draggableTask != nil)
            .accessibilityHidden(true)
        case .event(_, let dismissed):
            ZStack(alignment: .top) {
                shape.fill(tint.opacity(dismissed ? 0.25 : 0.85))
                Image(systemName: "calendar")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.top, (min(height, width) - 16) / 2)
            }
            .frame(width: width, height: height)
            .accessibilityHidden(true)
        }
    }

    /// One gesture for both edits, so they can't compete: long-press the node, then drag. Starting on the bottom
    /// grip resizes; anywhere else moves. The long press keeps a plain swipe free for scrolling.
    private var moveGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                // The first update after the long press has no drag yet; wait for one, so the mode comes from
                // where the finger actually is.
                guard case .second(true, let drag?) = value else { return }
                if dragMode == nil {
                    let startY = drag.startLocation.y - nodeFrame.minY
                    let mode: DragMode = startY > nodeFrame.height - TimelineMetrics.gripHeight ? .resize : .move
                    withAnimation(.snappy(duration: 0.15)) {
                        dragMode = mode
                        isMoving = mode == .move
                    }
                    #if os(iOS)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    #endif
                }
                let translation = drag.translation.height
                if dragMode == .resize { resizeY = translation } else { moveY = translation }
            }
            .onEnded { _ in
                let mode = dragMode
                defer {
                    withAnimation(.snappy(duration: 0.2)) {
                        dragMode = nil
                        isMoving = false
                        moveY = 0
                        resizeY = 0
                    }
                }
                guard let task = draggableTask, let start = item.startMinute,
                    let model = services.task(withID: task.id)
                else { return }
                switch mode {
                case .move:
                    guard let newStart = previewStart, newStart != start else { return }
                    services.place(
                        model, on: item.day, minute: newStart, durationMinutes: duration ?? task.durationMinutes)
                case .resize:
                    guard let newDuration = previewDuration, newDuration != duration else { return }
                    services.place(model, on: item.day, minute: start, durationMinutes: newDuration)
                case nil:
                    return
                }
            }
    }

    private enum DragMode { case move, resize }

    /// The bar at the bottom of the node that marks where a resize starts.
    private var resizeGrip: some View {
        Capsule()
            .fill(.white.opacity(0.7))
            .frame(width: 14, height: 3)
            .padding(.bottom, 6)
            .allowsHitTesting(false)
    }

    /// An Anytime task, which can be dragged onto a free gap to give it a time.
    private var anytimeTask: AgendaTask? {
        if case .task(let task) = item.kind, !task.isCompleted { return task }
        return nil
    }

    private var tint: Color {
        switch item.kind {
        case .task(let task): Color(dayline: task.listColorHex) ?? .accentColor
        case .event(let event, _): Color(hex: event.colorHex) ?? .gray
        }
    }

    private var isDone: Bool {
        if case .task(let task) = item.kind { task.isCompleted } else { false }
    }

    private var isDismissed: Bool {
        if case .event(_, let dismissed) = item.kind { dismissed } else { false }
    }

    /// "9:00 – 9:45 AM · 45m", plus the calendar for events.
    private var detail: String? {
        var parts: [String] = []
        if let start = previewStart {
            if let length = previewDuration, length > 0 {
                parts.append("\(timeText(start)) – \(timeText(start + length))")
                parts.append(DayTimeline.durationText(minutes: length))
            } else {
                parts.append(timeText(start))
            }
        }
        if case .event(let event, _) = item.kind { parts.append(event.calendarTitle) }
        if case .task(let task) = item.kind, task.isRepeating { parts.append(String(localized: "repeats")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityLabel: String {
        var parts = [
            String(localized: item.kind.isTask ? "Task" : "Calendar event"), item.title,
            detail ?? String(localized: "all day"),
        ]
        if isDone { parts.append(String(localized: "completed")) }
        if isDismissed { parts.append(String(localized: "dismissed")) }
        return parts.joined(separator: ", ")
    }

    // MARK: - Actions

    private func open() {
        switch item.kind {
        case .task(let task): appState.selectedTaskID = task.id
        case .event: showsEvent = true
        }
    }

    @ViewBuilder
    private var menu: some View {
        switch item.kind {
        case .task(let task):
            TaskActionsMenu(ids: [task.id])
        case .event(let event, let dismissed):
            if dismissed {
                Button("Show in Dayline Again", systemImage: "eye") { services.undismiss(event) }
            } else {
                Button("Dismiss in Dayline", systemImage: "eye.slash") { services.dismiss(event) }
            }
            Button("Open in Calendar", systemImage: "calendar") { calendars.openInCalendar(event) }
        }
    }

    @ViewBuilder
    private var menuActions: some View {
        switch item.kind {
        case .task(let task):
            Button(task.isCompleted ? "Mark Incomplete" : "Complete") { services.toggleCompletion([task.id]) }
        case .event(let event, let dismissed):
            Button(dismissed ? "Show in Dayline Again" : "Dismiss in Dayline") {
                dismissed ? services.undismiss(event) : services.dismiss(event)
            }
            Button("Open in Calendar") { calendars.openInCalendar(event) }
        }
    }

    private func timeText(_ minute: Int) -> String {
        TimeOfDay(minutes: minute).map { DueText.time($0, on: item.day, calendar: appState.calendar) } ?? ""
    }
}

extension AgendaItem.Kind {
    fileprivate var isTask: Bool {
        if case .task = self { true } else { false }
    }
}

extension AgendaMode {
    /// For the view menus.
    var symbolName: String {
        switch self {
        case .list: "list.bullet"
        case .day: "calendar.day.timeline.left"
        case .threeDay: "rectangle.split.3x1"
        case .week: "calendar"
        case .month: "calendar.badge.clock"
        case .timeline: "timeline.selection"
        }
    }
}
