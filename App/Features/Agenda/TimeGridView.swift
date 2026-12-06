import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// Day, 3-Day and Week: hour rows, a now-line, an all-day strip, and laid-out blocks. Task blocks can be dragged to
/// another time or day (15-minute snaps) and resized from the bottom edge; all-day and unscheduled tasks can be dropped
/// in; clicking an empty slot opens Quick Add for that time.
struct TimeGridView: View {
    let days: [AgendaDay]

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    static let hourHeight: Double = 52
    static let gutter: Double = 44

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        ForEach(days) { day in
                            DayColumn(day: day)
                                .overlay(alignment: .leading) { Divider() }
                        }
                    }
                    .frame(height: Self.hourHeight * 24)
                    .background(alignment: .top) {
                        // Invisible anchors to scroll to, one per hour. Laid out in a stack: `.offset` only moves
                        // drawing, so offset anchors all sat at the top as far as `scrollTo` could tell.
                        VStack(spacing: 0) {
                            ForEach(0..<24) { hour in
                                Color.clear.frame(height: Self.hourHeight).id(hour)
                            }
                        }
                    }
                }
                .task {
                    await Task.yield()  // after the first layout pass
                    let containsToday = days.contains { $0.day == appState.today }
                    let hour = containsToday ? max(Calendar.current.component(.hour, from: appState.now()) - 1, 0) : 8
                    proxy.scrollTo(hour, anchor: .top)
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter, height: 1)
                ForEach(days) { day in
                    let isToday = day.day == appState.today
                    VStack(spacing: 0) {
                        Text(day.day.startDate(in: appState.calendar).formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(day.day.day)")
                            .font(.title3.weight(isToday ? .bold : .regular))
                            .foregroundStyle(isToday ? Color.accentColor : .primary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            // All-day strip.
            HStack(alignment: .top, spacing: 0) {
                Text("all-day").font(.caption2).foregroundStyle(.secondary).frame(width: Self.gutter)
                ForEach(days) { day in
                    VStack(spacing: 2) {
                        ForEach(day.allDay.prefix(4)) { item in
                            AgendaChip(item: item, compact: true)
                        }
                        if day.allDay.count > 4 {
                            Text("+\(day.allDay.count - 4) more").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 22, alignment: .top)
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { payloads, _ in
                        _ = drop(payloads, on: day.day, at: nil)
                    }
                }
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 4)
    }

    private var hourLabels: some View {
        VStack(spacing: 0) {
            ForEach(0..<24) { hour in
                Text(hourText(hour))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: Self.gutter, height: Self.hourHeight, alignment: .topTrailing)
                    .padding(.trailing, 4)
                    .offset(y: -6)
            }
        }
        .frame(width: Self.gutter)
    }

    private func hourText(_ hour: Int) -> String {
        guard hour > 0 else { return "" }
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? .now
        return date.formatted(.dateTime.hour())
    }

    /// Drops of `dayline-task:<uuid>` payloads (all-day chips, the Unscheduled drawer, other days).
    func drop(_ payloads: [String], on day: LocalDay, at minute: Int?) -> Bool {
        let ids = payloads.compactMap(TaskDrag.taskID)
        for id in ids {
            guard let task = services.task(withID: id) else { continue }
            let duration = minute == nil ? nil : (task.durationMinutes ?? services.settings().defaultDuration)
            services.place(task, on: day, minute: minute, durationMinutes: duration)
        }
        return !ids.isEmpty
    }
}

/// One day's column in the grid.
private struct DayColumn: View {
    let day: AgendaDay

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    private var hourHeight: Double { TimeGridView.hourHeight }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                // Hour lines and the empty-slot target.
                VStack(spacing: 0) {
                    ForEach(0..<24) { _ in
                        Rectangle().fill(.clear).frame(height: hourHeight)
                            .overlay(alignment: .top) { Divider().opacity(0.6) }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    let minute = AgendaGeometry.minute(atY: location.y, hourHeight: hourHeight, snap: 30)
                    appState.presentQuickAdd(placement: NewTaskPlacement(dueDay: day.day, dueMinute: minute))
                }
                .dropDestination(for: String.self) { payloads, location in
                    let minute = AgendaGeometry.minute(atY: location.y, hourHeight: hourHeight)
                    return dropTasks(payloads, minute: minute)
                }

                // The calendar day of now (not the logical day): after midnight but before the day ends, the line
                // belongs on the new date's column at its clock time (m10).
                if day.day == LocalDay(appState.now(), calendar: appState.calendar) { NowLine(hourHeight: hourHeight) }

                ForEach(TimelineLayout.layout(day.timed), id: \.id) { frame in
                    if let item = day.timed.first(where: { $0.id == frame.id }) {
                        let columnWidth = (width - 4) / Double(frame.columnCount)
                        TimedBlock(
                            item: item, frame: frame, hourHeight: hourHeight,
                            dayWidth: width, onMoveDays: moveAcrossDays
                        )
                        .frame(width: max(columnWidth - 2, 10), height: blockHeight(frame))
                        .offset(
                            x: 2 + Double(frame.column) * columnWidth, y: Double(frame.startMinute) / 60 * hourHeight)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func blockHeight(_ frame: TimelineFrame) -> Double {
        max(Double(frame.endMinute - frame.startMinute) / 60 * hourHeight - 1, 14)
    }

    private func dropTasks(_ payloads: [String], minute: Int) -> Bool {
        let ids = payloads.compactMap(TaskDrag.taskID)
        for id in ids {
            guard let task = services.task(withID: id) else { continue }
            services.place(
                task, on: day.day, minute: minute,
                durationMinutes: task.durationMinutes ?? services.settings().defaultDuration)
        }
        return !ids.isEmpty
    }

    /// A horizontal drag by whole day widths moves the task to another day of the same view.
    private func moveAcrossDays(_ dayOffset: Int) -> LocalDay { day.day.adding(days: dayOffset) }
}

/// A timed task or event in the grid.
private struct TimedBlock: View {
    let item: AgendaItem
    let frame: TimelineFrame
    let hourHeight: Double
    let dayWidth: Double
    let onMoveDays: (Int) -> LocalDay

    @Environment(AppServices.self) private var services
    @State private var dragOffset: CGSize = .zero
    @State private var resizeDelta: Double = 0
    @State private var isHovering = false

    /// The handle is always draggable but only drawn where it won't sit on the text: on hover (Mac) or on blocks
    /// tall enough to have room (touch), and while resizing.
    private var showsHandle: Bool {
        if resizeDelta != 0 || isHovering { return true }
        #if os(iOS)
            guard let start = item.startMinute, let end = item.endMinute else { return false }
            return end - start >= 45
        #else
            return false
        #endif
    }

    var body: some View {
        AgendaChip(item: item, compact: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.bottom, resizeDelta)
            .overlay(alignment: .bottom) {
                if case .task = item.kind { resizeHandle }
            }
            .offset(dragOffset)
            .zIndex(dragOffset == .zero && resizeDelta == 0 ? 0 : 1)
            .gesture(moveGesture, isEnabled: isTask)
            .onHover { isHovering = $0 }
    }

    private var isTask: Bool {
        if case .task(let task) = item.kind { return !task.isCompleted }
        return false
    }

    private var task: AgendaTask? {
        if case .task(let task) = item.kind { return task }
        return nil
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { dragOffset = $0.translation }
            .onEnded { value in
                defer { dragOffset = .zero }
                guard let task, let start = item.startMinute else { return }
                let minutes = Int(value.translation.height / hourHeight * 60)
                let newStart = AgendaGeometry.moved(start: start, byMinutes: minutes)
                let dayShift = Int((value.translation.width / max(dayWidth, 1)).rounded())
                guard let model = services.task(withID: task.id) else { return }
                services.place(
                    model, on: onMoveDays(dayShift), minute: newStart,
                    durationMinutes: task.durationMinutes ?? (item.endMinute.map { $0 - start }))
            }
    }

    private var resizeHandle: some View {
        Capsule()
            .fill(.secondary.opacity(showsHandle ? 0.6 : 0))
            .frame(width: 18, height: 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { resizeDelta = $0.translation.height }
                    .onEnded { value in
                        defer { resizeDelta = 0 }
                        guard let task, let start = item.startMinute, let model = services.task(withID: task.id)
                        else { return }
                        let duration = (item.endMinute ?? start + 30) - start
                        let newDuration = AgendaGeometry.resized(
                            start: start, duration: duration, byMinutes: Int(value.translation.height / hourHeight * 60)
                        )
                        services.place(model, on: item.day, minute: start, durationMinutes: newDuration)
                    }
            )
            .accessibilityLabel("Change duration")
    }
}

/// The red current-time line.
private struct NowLine: View {
    let hourHeight: Double
    @Environment(AppState.self) private var appState
    @State private var now = Date()

    var body: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        let y = (Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60) * hourHeight
        HStack(spacing: 0) {
            Circle().fill(Color.danger).frame(width: 8, height: 8)
            Rectangle().fill(Color.danger).frame(height: 1.5)
        }
        .offset(x: -4, y: y - 4)
        .allowsHitTesting(false)
        .task {
            while !Task.isCancelled {
                now = appState.now()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

/// Text a dragged task carries: `dayline-task:<uuid>`.
enum TaskDrag {
    static func payload(_ id: UUID) -> String { "dayline-task:\(id.uuidString)" }

    static func taskID(_ text: String) -> UUID? {
        guard text.hasPrefix("dayline-task:") else { return nil }
        return UUID(uuidString: String(text.dropFirst("dayline-task:".count)))
    }
}
