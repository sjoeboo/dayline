import AppIntents
import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI
import WidgetKit

// The Today and Upcoming widgets (PROJECT.md §5.10, D31). Entries are plain values built on the main actor from the
// shared store; checkboxes run `CompleteTaskIntent` in place.

struct TaskWidgetEntry: TimelineEntry {
    let date: Date
    let today: LocalDay
    let overdue: [WidgetTask]
    let dueToday: [WidgetTask]
    let upcoming: [(day: LocalDay, tasks: [WidgetTask])]
    let filterName: String?
    let accent: String
    let showsListColor: Bool
    /// Tasks completed on the logical day, for the Lock Screen ring. Nil when a filter is set: completions aren't
    /// filtered by list or tag, so the ring would mix counts.
    var doneToday: Int?

    /// Sample tasks for the widget gallery and redacted placeholders: an overdue one, times, priorities, list
    /// colours, and more than a medium widget holds, so the gallery shows what the widget does.
    static func placeholder(_ date: Date) -> TaskWidgetEntry {
        let today = LocalDay(date, calendar: .current)
        func task(
            _ title: String, _ day: LocalDay, _ minute: Int? = nil, _ priority: Priority = .none,
            _ color: DaylinePalette? = nil
        ) -> WidgetTask {
            WidgetTask(
                id: UUID(), title: title, dueDay: day, dueMinute: minute, priority: priority, listColorHex: color?.key)
        }
        let overdue = [task("Renew passport", today.adding(days: -1), nil, .high, .red)]
        let dueToday = [
            task("Gym", today, 7 * 60, .none, .green),
            task("Call the dentist", today, nil, .medium),
            task("Write the release notes", today, 10 * 60, .none, .purple),
            task("Groceries", today, 17 * 60 + 30, .none, .green),
            task("Water the plants", today),
            task("Book flights", today, nil, .low, .blue),
        ]
        let upcoming: [(day: LocalDay, tasks: [WidgetTask])] = [
            (today, Array(dueToday.prefix(3))),
            (today.adding(days: 1), [task("Pay rent", today.adding(days: 1), nil, .high, .red)]),
            (today.adding(days: 3), [task("Team offsite", today.adding(days: 3), 9 * 60, .none, .purple)]),
        ]
        return TaskWidgetEntry(
            date: date, today: today, overdue: overdue, dueToday: dueToday, upcoming: upcoming, filterName: nil,
            accent: "", showsListColor: true, doneToday: 3)
    }
}

struct TaskWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TaskWidgetEntry { .placeholder(.now) }

    func snapshot(for configuration: TaskWidgetConfiguration, in context: Context) async -> TaskWidgetEntry {
        context.isPreview ? .placeholder(.now) : await entry(for: configuration)
    }

    /// One entry now; refresh at the next logical-day boundary (the rollover hour), or sooner when the app writes.
    func timeline(for configuration: TaskWidgetConfiguration, in context: Context) async -> Timeline<TaskWidgetEntry> {
        let entry = await entry(for: configuration)
        let next = await MainActor.run {
            RolloverClock.nextBoundary(
                after: .now, calendar: SharedStore.calendar, dayEndsAtHour: SharedStore.settings.dayEndsAtHour)
        }
        return Timeline(entries: [entry], policy: .after(next))
    }

    @MainActor
    private func entry(for configuration: TaskWidgetConfiguration) -> TaskWidgetEntry {
        let settings = SharedStore.settings
        ThemeState.current = settings.themes
        let today = SharedStore.today
        let tasks =
            (try? WidgetData.fetch(
                SharedStore.container.mainContext, filter: configuration.filter, through: today.adding(days: 7))) ?? []
        let split = WidgetData.today(tasks, today: today)
        return TaskWidgetEntry(
            date: .now, today: today, overdue: split.overdue, dueToday: split.today,
            upcoming: WidgetData.upcoming(tasks, from: today), filterName: configuration.filterName,
            accent: settings.accentColor, showsListColor: settings.showListColorInRows,
            doneToday: configuration.filterName == nil ? doneToday(today, settings: settings) : nil)
    }

    /// Completions on the logical day, counted as the Today ring counts them.
    @MainActor
    private func doneToday(_ today: LocalDay, settings: DaylineSettings) -> Int {
        // From yesterday's start covers any rollover hour; `CompletionStats` picks out the logical day.
        let since = today.startDate(in: SharedStore.calendar).addingTimeInterval(-86_400)
        let completions =
            (try? SharedStore.container.mainContext.fetch(CompletionStats.descriptor(since: since))) ?? []
        return CompletionStats(
            completions.map(CompletionSnapshot.init), today: today, calendar: SharedStore.calendar,
            dayEndsAtHour: settings.dayEndsAtHour
        ).today
    }
}

// MARK: - Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "TodayWidget", intent: TaskWidgetConfiguration.self, provider: TaskWidgetProvider()
        ) {
            entry in
            TodayWidgetView(entry: entry)
                .daylineWidgetBackground()
                .widgetURL(DeepLink.today.url)
        }
        .configurationDisplayName("Today")
        .description("What's due today, with overdue tasks. Check them off right here.")
        .supportedFamilies(Self.families)
    }

    static var families: [WidgetFamily] {
        #if os(iOS)
            [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline]
        #else
            [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

struct TodayWidgetView: View {
    let entry: TaskWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.calendar) private var calendar

    private var all: [WidgetTask] { entry.overdue + entry.dueToday }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemLarge: list(lines: 10)
            #if os(iOS)
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                case .accessoryInline: inline
            #endif
            default: list(lines: 5)
            }
        }
        .tint(Color.daylineAccent(entry.accent) ?? .accentColor)
    }

    private var title: String { entry.filterName ?? String(localized: "Today") }

    /// A big count to read from across the room, the overdue count if any, and the next two tasks to check off.
    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if !entry.overdue.isEmpty {
                    Text("\(entry.overdue.count) late").font(.caption2.weight(.semibold)).foregroundStyle(Color.danger)
                }
            }
            Text("\(all.count)")
                .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.tint)
                .widgetAccentable()
                .contentTransition(.numericText())
            Spacer(minLength: 0)
            if all.isEmpty {
                Label("All clear", systemImage: "sun.max").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(all.prefix(2)) { task in
                WidgetTaskRow(task: task, entry: entry, isOverdue: false, showsDetail: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Medium and large: overdue then today, fitted to `lines` rows with a "+N more" row when they don't all fit.
    private func list(lines: Int) -> some View {
        let fitted = WidgetData.fit(all, lines: lines)
        let overdue = fitted.shown.filter { entry.overdue.contains($0) }
        let dueToday = fitted.shown.filter { !entry.overdue.contains($0) }
        // Section labels only on the large size, and only when both kinds are showing.
        let labelled = family == .systemLarge && !overdue.isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: title, count: all.count)
            if all.isEmpty { EmptyDay() }
            if labelled { SectionLabel(text: String(localized: "Overdue"), color: .danger) }
            ForEach(overdue) { WidgetTaskRow(task: $0, entry: entry, isOverdue: true) }
            if labelled, !dueToday.isEmpty { SectionLabel(text: String(localized: "Today"), color: .secondary) }
            ForEach(dueToday) { WidgetTaskRow(task: $0, entry: entry, isOverdue: false) }
            MoreRow(count: fitted.more)
            Spacer(minLength: 0)
        }
    }

    #if os(iOS)
        /// A ring of done against still due, as at the top of Today, with what's left in the middle. With a filter
        /// set (no matching done count) it's the plain count.
        @ViewBuilder
        private var circular: some View {
            if let done = entry.doneToday {
                let progress = TodayProgress(done: done, remaining: all.count)
                Gauge(value: progress.fraction) {
                    Image(systemName: "checklist")
                } currentValueLabel: {
                    if progress.isClear {
                        Image(systemName: "checkmark").font(.title3.bold())
                    } else {
                        Text("\(all.count)").font(.title2.bold())
                    }
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text("\(all.count)").font(.title2.bold())
                        Image(systemName: "checklist").font(.caption2)
                    }
                }
                .widgetAccentable()
            }
        }

        private var rectangular: some View {
            VStack(alignment: .leading, spacing: 1) {
                Text("Today · \(all.count)").font(.headline).widgetAccentable()
                ForEach(all.prefix(2)) { task in
                    // The time first: on the Lock Screen "when" is the question.
                    if let time = WidgetTaskRow.timeText(task, calendar: calendar) {
                        Text("\(Text(time).monospacedDigit()) \(task.title)").lineLimit(1)
                    } else {
                        Text(task.title).lineLimit(1)
                    }
                }
                if all.isEmpty { Text("All clear") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private var inline: some View {
            Text(all.first.map { "\(all.count) today · \($0.title)" } ?? String(localized: "Nothing due today"))
        }
    #endif
}

// MARK: - Upcoming

struct UpcomingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "UpcomingWidget", intent: TaskWidgetConfiguration.self, provider: TaskWidgetProvider()
        ) { entry in
            UpcomingWidgetView(entry: entry)
                .daylineWidgetBackground()
        }
        .configurationDisplayName("Upcoming")
        .description("The next seven days, grouped by day.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct UpcomingWidgetView: View {
    let entry: TaskWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.calendar) private var calendar

    var body: some View {
        let lines = family == .systemLarge ? 11 : 5
        let total = entry.upcoming.reduce(0) { $0 + $1.tasks.count }
        let all = Self.rows(entry.upcoming, limit: lines)
        // When tasks are left out, give up one row for the "+N more" line.
        let rows = Self.taskCount(all) < total ? Self.rows(entry.upcoming, limit: lines - 1) : all
        VStack(alignment: .leading, spacing: 3) {
            WidgetHeader(title: entry.filterName ?? String(localized: "Upcoming"), count: nil)
            if entry.upcoming.isEmpty {
                Text("Nothing in the next 7 days").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(rows, id: \.id) { row in
                switch row {
                case .day(let day):
                    Text(DueText.day(day, today: entry.today, calendar: calendar))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(day == entry.today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .padding(.top, 2)
                case .task(let task):
                    WidgetTaskRow(task: task, entry: entry, isOverdue: false)
                }
            }
            MoreRow(count: total - Self.taskCount(rows))
            Spacer(minLength: 0)
        }
        .tint(Color.daylineAccent(entry.accent) ?? .accentColor)
    }

    enum Row {
        case day(LocalDay)
        case task(WidgetTask)

        var id: String {
            switch self {
            case .day(let day): "day-\(day)"
            case .task(let task): task.id.uuidString
            }
        }
    }

    static func taskCount(_ rows: [Row]) -> Int {
        rows.count { if case .task = $0 { true } else { false } }
    }

    /// Day headers and tasks, cut at `limit` lines without leaving a header with nothing under it.
    static func rows(_ groups: [(day: LocalDay, tasks: [WidgetTask])], limit: Int) -> [Row] {
        var rows: [Row] = []
        for group in groups {
            guard rows.count + 2 <= limit else { break }
            rows.append(.day(group.day))
            for task in group.tasks where rows.count < limit { rows.append(.task(task)) }
        }
        return rows
    }
}

// MARK: - Shared pieces

/// Title, count and a "+" that opens Quick Add. Tapping elsewhere opens the app (the widget's URL).
struct WidgetHeader: View {
    let title: String
    let count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.headline).widgetAccentable()
            if let count {
                Text("\(count)").font(.headline.monospacedDigit()).foregroundStyle(.tint).widgetAccentable()
            }
            Spacer(minLength: 4)
            Link(destination: DeepLink.newTask.url) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .widgetAccentable()
            }
            .accessibilityLabel("New Task")
        }
    }
}

/// A row: the checkbox completes in place; the rest opens the task in Dayline.
struct WidgetTaskRow: View {
    let task: WidgetTask
    let entry: TaskWidgetEntry
    let isOverdue: Bool
    /// Time, overdue date and list colour; the small widget has no room for them.
    var showsDetail = true
    @Environment(\.calendar) private var calendar

    var body: some View {
        HStack(spacing: 6) {
            // A Toggle, not a Button: WidgetKit flips it the moment it's tapped, before the intent finishes, so the
            // check shows straight away.
            Toggle(isOn: false, intent: CompleteTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                Text("Complete \(task.title)")
            }
            .toggleStyle(WidgetCheckboxStyle(color: task.priority == .none ? .secondary : task.priority.color))
            Link(destination: DeepLink.task(task.id).url) {
                HStack(spacing: 6) {
                    Text(task.title).font(.subheadline).lineLimit(1)
                    Spacer(minLength: 4)
                    if showsDetail { detail }
                }
            }
        }
        .invalidatableContent()
    }

    @ViewBuilder
    private var detail: some View {
        if let time = Self.timeText(task, calendar: calendar) {
            Text(time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        } else if isOverdue {
            Text(DueText.day(task.dueDay, today: entry.today, calendar: calendar))
                .font(.caption2).foregroundStyle(Color.danger)
        }
        if entry.showsListColor, let color = Color(dayline: task.listColorHex) {
            Circle().fill(color).frame(width: 6, height: 6)
        }
    }

    static func timeText(_ task: WidgetTask, calendar: Calendar) -> String? {
        guard let minute = task.dueMinute, let time = TimeOfDay(minutes: minute) else { return nil }
        return DueText.time(time, on: task.dueDay, calendar: calendar)
    }
}

/// The checkbox: a priority-tinted ring that fills with a check when tapped.
struct WidgetCheckboxStyle: ToggleStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(color))
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(configuration.isOn ? "Completed" : "Complete")
    }
}

private struct SectionLabel: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color).padding(.top, 2)
    }
}

/// "+3 more"; nothing when everything fits.
private struct MoreRow: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("+\(count) more").font(.caption).foregroundStyle(.secondary).padding(.leading, 22)
        }
    }
}

private struct EmptyDay: View {
    var body: some View {
        Label("Nothing due today", systemImage: "sun.max").font(.caption).foregroundStyle(.secondary)
    }
}

#Preview("Today", as: .systemSmall) {
    TodayWidget()
} timeline: {
    TaskWidgetEntry.placeholder(.now)
}

#Preview("Today", as: .systemMedium) {
    TodayWidget()
} timeline: {
    TaskWidgetEntry.placeholder(.now)
}

#Preview("Today", as: .systemLarge) {
    TodayWidget()
} timeline: {
    TaskWidgetEntry.placeholder(.now)
}

#Preview("Upcoming", as: .systemMedium) {
    UpcomingWidget()
} timeline: {
    TaskWidgetEntry.placeholder(.now)
}

extension View {
    /// The theme's card color under a named theme (D50); the system's widget fill otherwise.
    func daylineWidgetBackground() -> some View { modifier(WidgetBackground()) }
}

/// Light and dark can use different themes, either possibly the system's (D50), so this reads the color scheme.
private struct WidgetBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if ThemeState.current.isSystem(dark: colorScheme == .dark) {
            content.containerBackground(.fill.tertiary, for: .widget)
        } else {
            content.containerBackground(Color.daylineCard, for: .widget)
        }
    }
}
