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

    static func placeholder(_ date: Date) -> TaskWidgetEntry {
        let today = LocalDay(date, calendar: .current)
        let sample = ["Call the dentist", "Groceries", "Review pull request"].enumerated().map { index, title in
            WidgetTask(id: UUID(), title: title, dueDay: today, dueMinute: index == 1 ? 17 * 60 + 30 : nil)
        }
        return TaskWidgetEntry(
            date: date, today: today, overdue: [], dueToday: sample, upcoming: [(today, sample)], filterName: nil,
            accent: "", showsListColor: true)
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
        let today = SharedStore.today
        let tasks =
            (try? WidgetData.fetch(
                SharedStore.container.mainContext, filter: configuration.filter, through: today.adding(days: 7))) ?? []
        let split = WidgetData.today(tasks, today: today)
        return TaskWidgetEntry(
            date: .now, today: today, overdue: split.overdue, dueToday: split.today,
            upcoming: WidgetData.upcoming(tasks, from: today), filterName: configuration.filterName,
            accent: settings.accentColor, showsListColor: settings.showListColorInRows)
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
                .containerBackground(.fill.tertiary, for: .widget)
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

    private var all: [WidgetTask] { entry.overdue + entry.dueToday }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemLarge: large
            #if os(iOS)
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                case .accessoryInline: inline
            #endif
            default: medium
            }
        }
        .tint(Color(dayline: entry.accent) ?? .accentColor)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(entry.filterName ?? String(localized: "Today")).font(.headline)
            Spacer()
            Text("\(all.count)").font(.headline.monospacedDigit()).foregroundStyle(.tint)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            ForEach(all.prefix(3)) { task in
                Text(task.title).font(.caption).lineLimit(1)
                    .foregroundStyle(entry.overdue.contains(task) ? .red : .primary)
            }
            Spacer(minLength: 0)
            if all.isEmpty { Text("All clear").font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if all.isEmpty { EmptyDay() }
            ForEach(all.prefix(5)) { task in
                WidgetTaskRow(task: task, entry: entry, isOverdue: entry.overdue.contains(task))
            }
            Spacer(minLength: 0)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if all.isEmpty { EmptyDay() }
            if !entry.overdue.isEmpty {
                Text("Overdue").font(.caption.weight(.semibold)).foregroundStyle(.red)
                ForEach(entry.overdue.prefix(4)) { WidgetTaskRow(task: $0, entry: entry, isOverdue: true) }
                if !entry.dueToday.isEmpty {
                    Text("Today").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 2)
                }
            }
            ForEach(entry.dueToday.prefix(entry.overdue.isEmpty ? 10 : 6)) {
                WidgetTaskRow(task: $0, entry: entry, isOverdue: false)
            }
            Spacer(minLength: 0)
        }
    }

    #if os(iOS)
        private var circular: some View {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(all.count)").font(.title2.bold())
                    Image(systemName: "checklist").font(.caption2)
                }
            }
            .widgetAccentable()
        }

        private var rectangular: some View {
            VStack(alignment: .leading, spacing: 1) {
                Text("Today · \(all.count)").font(.headline).widgetAccentable()
                ForEach(all.prefix(2)) { Text($0.title).lineLimit(1) }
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
                .containerBackground(.fill.tertiary, for: .widget)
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
        let limit = family == .systemLarge ? 11 : 4
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.filterName ?? String(localized: "Upcoming")).font(.headline)
            if entry.upcoming.isEmpty {
                Text("Nothing in the next 7 days").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Self.rows(entry.upcoming, limit: limit), id: \.id) { row in
                switch row {
                case .day(let day):
                    Text(DueText.day(day, today: entry.today, calendar: calendar))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(day == entry.today ? Color.accentColor : .secondary)
                        .padding(.top, 2)
                case .task(let task):
                    WidgetTaskRow(task: task, entry: entry, isOverdue: false)
                }
            }
            Spacer(minLength: 0)
        }
        .tint(Color(dayline: entry.accent) ?? .accentColor)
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

struct WidgetTaskRow: View {
    let task: WidgetTask
    let entry: TaskWidgetEntry
    let isOverdue: Bool
    @Environment(\.calendar) private var calendar

    var body: some View {
        HStack(spacing: 6) {
            Button(intent: CompleteTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                Image(systemName: "circle")
                    .foregroundStyle(task.priority == .none ? Color.secondary : task.priority.color)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Complete \(task.title)")
            Text(task.title).font(.subheadline).lineLimit(1)
            Spacer(minLength: 4)
            if let minute = task.dueMinute, let time = TimeOfDay(minutes: minute) {
                Text(DueText.time(time, on: task.dueDay, calendar: calendar))
                    .font(.caption2).foregroundStyle(.secondary)
            } else if isOverdue {
                Text(DueText.day(task.dueDay, today: entry.today, calendar: calendar))
                    .font(.caption2).foregroundStyle(.red)
            }
            if entry.showsListColor, let color = Color(dayline: task.listColorHex) {
                Circle().fill(color).frame(width: 6, height: 6)
            }
        }
    }
}

private struct EmptyDay: View {
    var body: some View {
        Label("Nothing due today", systemImage: "sun.max").font(.caption).foregroundStyle(.secondary)
    }
}
