import AppIntents
import DaylineCore
import DaylineModels
import DaylineRecurrence
import EventKit
import SwiftData
import SwiftUI
import WidgetKit

#if os(iOS)

    // The Timeline widget (PROJECT.md §5.10, D50): the rest of today as the agenda's Timeline shows it, with tasks and
    // calendar events. The day is built exactly as the app builds it (`AgendaMerge` → `DayTimeline`); what fits is
    // `TimelineWidgetContent`. Entries are spaced so the now marker and the free time stay current without reloads.

    struct TimelineWidgetEntry: TimelineEntry {
        let date: Date
        let day: AgendaDay
        let nowMinute: Int?
        /// Whether Dayline can read calendars; when it can't, the larger sizes say how to get events in.
        let showsCalendarHint: Bool
        let accent: String
        let showsListColor: Bool
        var showsFreeTime = true
        /// Open tasks due before today.
        var overdue: [AgendaItem] = []

        func content(lines: Int, showsGaps: Bool = true) -> TimelineWidgetContent {
            TimelineWidgetContent(
                DayTimeline(day, nowMinute: nowMinute), nowMinute: nowMinute, lines: lines,
                showsGaps: showsGaps && showsFreeTime, overdue: overdue)
        }

        /// A believable day for the gallery: a holiday, events and tasks around 10:15, an Anytime task.
        static func placeholder(_ date: Date) -> TimelineWidgetEntry {
            let calendar = Calendar.current
            let today = LocalDay(date, calendar: calendar)
            func task(
                _ title: String, _ start: Int?, _ length: Int? = nil, _ color: DaylinePalette? = nil, done: Bool = false
            )
                -> AgendaItem
            {
                let task = AgendaTask(
                    id: UUID(), title: title, dueDay: today, dueMinute: start, durationMinutes: length,
                    isCompleted: done,
                    listColorHex: color?.key)
                return AgendaItem(
                    kind: .task(task), day: today, startMinute: start, endMinute: start.map { $0 + (length ?? 30) })
            }
            func event(_ title: String, _ start: Int?, _ end: Int?, _ hex: String) -> AgendaItem {
                let begin = today.startDate(in: calendar).addingTimeInterval(TimeInterval((start ?? 0) * 60))
                let record = EventRecord(
                    externalID: title, title: title, start: begin,
                    end: begin.addingTimeInterval(TimeInterval(((end ?? 1440) - (start ?? 0)) * 60)),
                    isAllDay: start == nil,
                    calendarID: "sample", location: nil, notes: nil, url: nil)
                let info = CalendarInfo(id: "sample", title: "Work", colorHex: hex, sourceTitle: "iCloud")
                return AgendaItem(
                    kind: .event(AgendaEvent(record, calendar: info, calendar: calendar), isDismissed: false),
                    day: today,
                    startMinute: start, endMinute: end)
            }
            let day = AgendaDay(
                day: today,
                allDay: [event("Team offsite week", nil, nil, "#FF9500"), task("Call the dentist", nil)],
                timed: [
                    task("Gym", 7 * 60, 60, .green, done: true),
                    event("Standup", 9 * 60 + 30, 9 * 60 + 45, "#0A84FF"),
                    task("Write the release notes", 10 * 60, 90, .purple),
                    event("Lunch with Sam", 12 * 60 + 30, 13 * 60 + 30, "#30D158"),
                    event("Design review", 15 * 60, 16 * 60, "#0A84FF"),
                    task("Groceries", 17 * 60 + 30, 45, .green),
                ])
            return TimelineWidgetEntry(
                date: date, day: day, nowMinute: 10 * 60 + 15, showsCalendarHint: false, accent: "",
                showsListColor: true)
        }
    }

    /// The widget's one option.
    struct TimelineWidgetConfiguration: WidgetConfigurationIntent {
        static let title: LocalizedStringResource = "Timeline"
        static let description = IntentDescription("The rest of your day: tasks, calendar events and free time.")

        @Parameter(title: "Show Free Time", default: true) var showsFreeTime: Bool

        init() {}
    }

    struct TimelineWidgetProvider: AppIntentTimelineProvider {
        func placeholder(in context: Context) -> TimelineWidgetEntry { .placeholder(.now) }

        func snapshot(for configuration: TimelineWidgetConfiguration, in context: Context) async -> TimelineWidgetEntry
        {
            if context.isPreview { return .placeholder(.now) }
            return await Self.entries(now: .now, limit: 1, configuration: configuration).first ?? .placeholder(.now)
        }

        func timeline(for configuration: TimelineWidgetConfiguration, in context: Context) async -> Timeline<
            TimelineWidgetEntry
        > {
            Timeline(entries: await Self.entries(now: .now, limit: 30, configuration: configuration), policy: .atEnd)
        }

        /// Entries from now: every quarter hour and at each start and end, for up to six hours or to the end of the
        /// logical day, whichever is first. Tasks and events are read once; each entry only moves "now".
        @MainActor
        static func entries(now: Date, limit: Int, configuration: TimelineWidgetConfiguration) -> [TimelineWidgetEntry]
        {
            let settings = SharedStore.settings
            ThemeState.current = settings.themes
            let calendar = SharedStore.calendar
            let today = SharedStore.today
            let day = agendaDay(today, settings: settings, calendar: calendar)
            let overdue = overdueItems(today)
            let access = EKEventStore.authorizationStatus(for: .event) == .fullAccess

            let nowMinute = TimelineWidgetData.minute(of: now, on: today, calendar: calendar)
            let boundary = RolloverClock.nextBoundary(
                after: now, calendar: calendar, dayEndsAtHour: settings.dayEndsAtHour)
            let dayEnd = TimelineWidgetData.minute(of: boundary, on: today, calendar: calendar)
            let minutes = TimelineWidgetData.refreshMinutes(
                day, from: nowMinute, through: min(nowMinute + 6 * 60, dayEnd))
            let start = today.startDate(in: calendar)
            return minutes.prefix(limit).map { minute in
                TimelineWidgetEntry(
                    // The first entry is now itself, not the start of its minute.
                    date: minute == nowMinute ? now : start.addingTimeInterval(TimeInterval(minute * 60)),
                    day: day, nowMinute: minute, showsCalendarHint: !access, accent: settings.accentColor,
                    showsListColor: settings.showListColorInRows, showsFreeTime: configuration.showsFreeTime,
                    overdue: overdue)
            }
        }

        /// Open tasks due before today, untimed on the widget: their time was on another day.
        @MainActor
        private static func overdueItems(_ today: LocalDay) -> [AgendaItem] {
            let tasks = (try? SharedStore.container.mainContext.fetch(TaskQueries.overdue(today))) ?? []
            return tasks.compactMap(AgendaTask.init).map {
                AgendaItem(kind: .task($0), day: $0.dueDay, startMinute: nil, endMinute: nil)
            }
        }

        /// Today as the agenda builds it: dated tasks (done ones too, as the app shows them), visible calendars' events
        /// and dismissals.
        @MainActor
        private static func agendaDay(_ today: LocalDay, settings: DaylineSettings, calendar: Calendar) -> AgendaDay {
            let context = SharedStore.container.mainContext
            let tasks = ((try? context.fetch(TaskQueries.agenda(from: today, to: today))) ?? []).compactMap(
                AgendaTask.init)
            let dismissed = Set(
                ((try? context.fetch(FetchDescriptor<DismissedEvent>())) ?? []).compactMap { row in
                    LocalDay(row.occurrenceDay).map { DismissalKey(externalID: row.eventExternalID, occurrenceDay: $0) }
                })
            var events: [AgendaEvent] = []
            if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
                let source = StoreEventSource(store: EKEventStore())
                let selection = CalendarSelection(
                    store: DefaultsKeyValueStore(SharedStore.groupDefaults ?? .standard))
                let interval = DateInterval(
                    start: today.startDate(in: calendar), end: today.adding(days: 1).startDate(in: calendar))
                events = source.agendaEvents(
                    in: interval, visible: selection.visible(among: source.calendars()), calendar: calendar)
            }
            return AgendaMerge.days(
                [today], tasks: tasks, events: events, dismissed: dismissed,
                showDismissed: settings.showDismissedEvents,
                defaultDuration: settings.defaultDuration, calendar: calendar
            ).first ?? AgendaDay(day: today, allDay: [], timed: [])
        }
    }

    struct TimelineWidget: Widget {
        var body: some WidgetConfiguration {
            AppIntentConfiguration(
                kind: TimelineWidgetKind.kind, intent: TimelineWidgetConfiguration.self,
                provider: TimelineWidgetProvider()
            ) { entry in
                TimelineWidgetView(entry: entry)
                    .daylineWidgetBackground()
                    .widgetURL(DeepLink.timeline.url)
            }
            .configurationDisplayName("Timeline")
            .description("The rest of your day: tasks, calendar events and the free time between them.")
            .supportedFamilies([
                .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryInline,
                .accessoryCircular,
            ])
        }
    }

    // MARK: - Views

    struct TimelineWidgetView: View {
        let entry: TimelineWidgetEntry
        @Environment(\.widgetFamily) private var family

        var body: some View {
            Group {
                switch family {
                case .systemSmall: small
                case .systemMedium: medium
                case .systemExtraLarge: extraLarge
                case .accessoryRectangular: rectangular
                case .accessoryInline: inline
                case .accessoryCircular: circular
                default: large
                }
            }
            .tint(Color.daylineAccent(entry.accent) ?? .accentColor)
        }

        /// The date, then what's under way and next, without free time.
        private var small: some View {
            let content = entry.content(lines: 3, showsGaps: false)
            return VStack(alignment: .leading, spacing: 4) {
                DateHeader(day: entry.day.day, style: .inline)
                TimelineRows(content: content, entry: entry, metrics: .small)
                Spacer(minLength: 0)
            }
        }

        /// The date with all-day events and the Anytime count on the left, the timeline on the right.
        private var medium: some View {
            let content = entry.content(lines: 6)
            return HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    DateHeader(day: entry.day.day, style: .stacked)
                    ForEach(content.allDay.prefix(2)) { AllDayChip(item: $0) }
                    Spacer(minLength: 0)
                    AnytimeCount(overdue: content.overdue.count, anytime: content.anytime.count(where: \.isOpenTask))
                }
                .frame(width: 76, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    TimelineRows(content: content, entry: entry, metrics: .medium)
                    Spacer(minLength: 0)
                }
            }
        }

        /// Header, all-day events, the timeline, then Anytime tasks.
        private var large: some View {
            let probe = entry.content(lines: 1)
            let allDay = Array(probe.allDay.prefix(2))
            let untimed = probe.overdue + probe.anytime
            let anytime = WidgetData.fit(untimed, lines: untimed.isEmpty ? 0 : 3)
            let anytimeLines = anytime.shown.count + (anytime.more > 0 ? 1 : 0) + (untimed.isEmpty ? 0 : 1)
            let lines = max(11 - allDay.count - anytimeLines - (entry.showsCalendarHint ? 1 : 0), 4)
            let content = entry.content(lines: lines)
            return VStack(alignment: .leading, spacing: 4) {
                DateHeader(day: entry.day.day, style: .wide)
                ForEach(allDay) { AllDayChip(item: $0) }
                TimelineRows(content: content, entry: entry, metrics: .regular)
                Spacer(minLength: 0)
                AnytimeList(items: anytime.shown, more: anytime.more, entry: entry)
                if entry.showsCalendarHint { CalendarHint() }
            }
        }

        /// iPad: the timeline on the left, all-day events and Anytime tasks on the right.
        private var extraLarge: some View {
            let content = entry.content(lines: 12)
            let anytime = WidgetData.fit(content.overdue + content.anytime, lines: 9)
            return HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    DateHeader(day: entry.day.day, style: .wide)
                    TimelineRows(content: content, entry: entry, metrics: .regular)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 4) {
                    if !content.allDay.isEmpty {
                        Text("All Day").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(content.allDay.prefix(3)) { AllDayChip(item: $0) }
                    }
                    AnytimeList(items: anytime.shown, more: anytime.more, entry: entry)
                    Spacer(minLength: 0)
                    if entry.showsCalendarHint { CalendarHint() }
                }
                .frame(width: 220, alignment: .leading)
            }
        }

        /// For the Lock Screen: what's on now or next, and how many tasks are behind (late or untimed, overdue
        /// included). Fitted generously so every late task is counted; the views pick what fits.
        private var lockScreen: (next: [AgendaItem], behind: [AgendaItem]) {
            let content = entry.content(lines: 50, showsGaps: false)
            let now = entry.nowMinute ?? Int.min
            let timed = content.rows.compactMap { row -> AgendaItem? in
                if case .item(let item) = row { item } else { nil }
            }
            let late = timed.filter { $0.isLate(at: now) }
            return (timed.filter { !$0.isLate(at: now) }, late + content.untimedOpen)
        }

        /// Lock Screen: what's on now (or next) and what follows; then what's still to check off. Late tasks don't
        /// push the next meeting off the screen.
        private var rectangular: some View {
            let (next, behind) = lockScreen
            return VStack(alignment: .leading, spacing: 1) {
                if next.isEmpty {
                    Text(behind.isEmpty ? "Timeline" : "\(behind.count) left today").font(.headline).widgetAccentable()
                    if behind.isEmpty {
                        Text("Nothing else today").foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(next.prefix(behind.isEmpty ? 2 : 1).enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 4) {
                        Text(whenText(item)).monospacedDigit().widgetAccentable()
                        Text(item.title)
                    }
                    .font(index == 0 ? .headline : .caption)
                    .lineLimit(1)
                }
                ForEach(behind.prefix(next.isEmpty ? 2 : 1)) { item in
                    Label {
                        Text(item.title)
                    } icon: {
                        Image(systemName: "circle")
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
                if !next.isEmpty, behind.count > 1 {
                    Text("+\(behind.count - 1) more to check off").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        /// Lock Screen, above the clock: one line, the next thing or what's left.
        private var inline: some View {
            let (next, behind) = lockScreen
            return Group {
                if let item = next.first {
                    Text("\(whenText(item)) \(item.title)")
                } else if let first = behind.first {
                    Label(
                        behind.count == 1 ? first.title : String(localized: "\(behind.count) left to check off"),
                        systemImage: "circle.dashed")
                } else {
                    Label("Nothing else today", systemImage: "sun.max")
                }
            }
        }

        /// Lock Screen circle: when the next thing starts (or "Now"), else how many tasks are left, else a tick.
        private var circular: some View {
            let (next, behind) = lockScreen
            return ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if let item = next.first {
                        Image(systemName: "calendar.day.timeline.left").font(.caption2)
                        Text(shortTime(item))
                            .font(.system(.headline, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.6)
                    } else if !behind.isEmpty {
                        Text("\(behind.count)").font(.title2.bold())
                        Image(systemName: "checklist").font(.caption2)
                    } else {
                        Image(systemName: "checkmark").font(.title2.bold())
                    }
                }
                .padding(4)
            }
            .widgetAccentable()
        }

        /// "Now" for the item under way, else its start.
        private func whenText(_ item: AgendaItem) -> String {
            if let start = item.startMinute, let now = entry.nowMinute, start <= now { return String(localized: "Now") }
            return timeText(item.startMinute, on: item.day)
        }

        /// "Now", or the start without AM/PM ("2:30"): the circle is small.
        private func shortTime(_ item: AgendaItem) -> String {
            if let start = item.startMinute, let now = entry.nowMinute, start <= now { return String(localized: "Now") }
            guard let time = item.startMinute.flatMap(TimeOfDay.init(minutes:)) else { return "" }
            return item.day.date(at: time, in: .current).formatted(
                .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        }

        private func timeText(_ minute: Int?, on day: LocalDay) -> String {
            minute.flatMap(TimeOfDay.init(minutes:)).map { DueText.time($0, on: day, calendar: .current) } ?? ""
        }
    }

    /// Sizes for the two densities.
    struct TimelineRowMetrics {
        let rowHeight: CGFloat
        let gapHeight: CGFloat
        let timeWidth: CGFloat
        let titleFont: Font
        /// The time goes under the title (the small size has no room for a time column).
        var stacksTime = false
        /// "1h 30m" after the title, where there's room.
        var showsLength = true

        static let small = TimelineRowMetrics(
            rowHeight: 32, gapHeight: 0, timeWidth: 0, titleFont: .caption.weight(.medium), stacksTime: true)
        /// Six lines fit the medium size even when they're all items.
        static let medium = TimelineRowMetrics(
            rowHeight: 21, gapHeight: 14, timeWidth: 52, titleFont: .subheadline, showsLength: false)
        static let regular = TimelineRowMetrics(rowHeight: 24, gapHeight: 16, timeWidth: 52, titleFont: .subheadline)
        static let nodeWidth: CGFloat = 16
    }

    /// The rows, on one line that runs through the node column, with "+N more" and an empty state.
    struct TimelineRows: View {
        let content: TimelineWidgetContent
        let entry: TimelineWidgetEntry
        let metrics: TimelineRowMetrics

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(content.rows) { row in
                    switch row {
                    case .item(let item): TimelineItemRow(item: item, entry: entry, metrics: metrics)
                    case .gap(let start, let end): gap(minutes: end - start)
                    case .now(let minute): now(minute)
                    }
                }
                if content.more > 0 {
                    Text("+\(content.more) later")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, metrics.timeWidth + TimelineRowMetrics.nodeWidth + 12)
                        .frame(height: metrics.rowHeight, alignment: .leading)
                }
            }
            .background(alignment: .topLeading) {
                if content.rows.count > 1 {
                    Rectangle()
                        .fill(.secondary.opacity(0.35))
                        .frame(width: 2)
                        .padding(.vertical, 6)
                        .padding(.leading, metrics.timeWidth + (metrics.timeWidth > 0 ? 6 : 0) + 7)
                }
            }
            if !content.hasUpcoming { emptyState }
        }

        /// Nothing timed is left. Free only when every task is checked off too.
        private var emptyState: some View {
            Group {
                if content.openTasks > 0 {
                    Label("\(content.openTasks) left to check off", systemImage: "circle.dashed")
                } else if content.finished > 0 {
                    Label("Free for the rest of the day", systemImage: "checkmark.circle")
                } else {
                    Label("Nothing scheduled today", systemImage: "sun.max")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }

        @ViewBuilder
        private func gap(minutes: Int) -> some View {
            if metrics.gapHeight > 0 {
                Text("\(DayTimeline.durationText(minutes: minutes)) free")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, metrics.timeWidth + TimelineRowMetrics.nodeWidth + 12)
                    .frame(height: metrics.gapHeight, alignment: .leading)
                    .accessibilityLabel("\(DayTimeline.durationText(minutes: minutes)) free")
            }
        }

        private func now(_ minute: Int) -> some View {
            HStack(spacing: 6) {
                if metrics.timeWidth > 0 {
                    Text(
                        TimeOfDay(minutes: minute % TimeOfDay.minutesPerDay).map {
                            DueText.time($0, on: entry.day.day, calendar: .current)
                        } ?? ""
                    )
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.danger)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: metrics.timeWidth, alignment: .trailing)
                }
                Circle().fill(Color.danger).frame(width: 8, height: 8).frame(width: TimelineRowMetrics.nodeWidth)
                Rectangle().fill(Color.danger).frame(height: 1.5)
            }
            .frame(height: 10)
            .accessibilityLabel("Now")
        }
    }

    /// A task or event: start time, a node (a checkbox for tasks, a bar in the calendar's colour for events), title and
    /// length. Tapping the title opens the task, or the Timeline for an event.
    struct TimelineItemRow: View {
        let item: AgendaItem
        let entry: TimelineWidgetEntry
        let metrics: TimelineRowMetrics

        var body: some View {
            HStack(spacing: 6) {
                if metrics.timeWidth > 0 {
                    Text(time)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isLate ? AnyShapeStyle(Color.danger) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: metrics.timeWidth, alignment: .trailing)
                }
                node.frame(width: TimelineRowMetrics.nodeWidth)
                Link(destination: link) {
                    if metrics.stacksTime {
                        VStack(alignment: .leading, spacing: 0) {
                            title
                            Text(time).font(.caption2.monospacedDigit())
                                .foregroundStyle(isLate ? AnyShapeStyle(Color.danger) : AnyShapeStyle(.secondary))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        HStack(spacing: 4) {
                            title
                            Spacer(minLength: 2)
                            if isOverdue {
                                Text(DueText.day(item.day, today: entry.day.day, calendar: .current))
                                    .font(.caption2)
                                    .foregroundStyle(Color.danger)
                                    .lineLimit(1)
                            } else if metrics.showsLength, let length {
                                Text(DayTimeline.durationText(minutes: length))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
            .frame(height: metrics.rowHeight)
            .invalidatableContent()
        }

        private var title: some View {
            Text(item.title)
                .font(metrics.titleFont)
                .strikethrough(isDone)
                .foregroundStyle(isDone || isDismissed ? .secondary : .primary)
                .lineLimit(1)
        }

        @ViewBuilder
        private var node: some View {
            switch item.kind {
            case .task(let task) where task.isCompleted:
                Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(.tint)
                    .background(Circle().fill(.background).padding(1))
            case .task(let task):
                Toggle(isOn: false, intent: CompleteTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                    Text("Complete \(task.title)")
                }
                .toggleStyle(WidgetCheckboxStyle(color: taskColor(task)))
                .font(.footnote)
                .background(Circle().fill(.background).padding(1))
            case .event(let event, _):
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: event.colorHex) ?? .gray)
                    .frame(width: 5, height: max(metrics.rowHeight - 8, 10))
            }
        }

        /// Priority first, as task rows tint the checkbox, then the list colour.
        private func taskColor(_ task: AgendaTask) -> Color {
            if task.priority != .none { return task.priority.color }
            if entry.showsListColor, let color = Color(dayline: task.listColorHex) { return color }
            return .secondary
        }

        private var time: String {
            item.startMinute.flatMap(TimeOfDay.init(minutes:)).map {
                DueText.time($0, on: item.day, calendar: .current)
            } ?? ""
        }

        private var length: Int? {
            guard let start = item.startMinute, let end = item.endMinute, end > start else { return nil }
            return end - start
        }

        private var isDone: Bool { item.isDoneTask }

        /// Due on an earlier day.
        private var isOverdue: Bool { item.isOpenTask && item.day < entry.day.day }

        /// Overdue, or today with its time gone by.
        private var isLate: Bool { isOverdue || entry.nowMinute.map(item.isLate(at:)) == true }

        private var isDismissed: Bool {
            if case .event(_, let dismissed) = item.kind { dismissed } else { false }
        }

        private var link: URL {
            if case .task(let task) = item.kind { DeepLink.task(task.id).url } else { DeepLink.timeline.url }
        }
    }

    /// "FRI" over "5", Calendar style, "FRI 5" on one line in the small size, or "Friday, December 5" on the larger
    /// sizes, where "+" opens Quick Add.
    private struct DateHeader: View {
        enum Style { case inline, stacked, wide }

        let day: LocalDay
        let style: Style

        var body: some View {
            let date = day.startDate(in: .current)
            HStack(alignment: .firstTextBaseline) {
                switch style {
                case .inline:
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        weekday
                        Text(date, format: .dateTime.day()).font(.title3.weight(.semibold))
                    }
                case .stacked:
                    VStack(alignment: .leading, spacing: -2) {
                        weekday
                        Text(date, format: .dateTime.day()).font(.title.weight(.semibold))
                    }
                case .wide:
                    HStack(spacing: 4) {
                        Text(date, format: .dateTime.weekday(.wide)).foregroundStyle(.tint).widgetAccentable()
                        Text(date, format: .dateTime.month(.wide).day())
                    }
                    .font(.headline)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                if style == .wide {
                    Link(destination: DeepLink.newTask.url) {
                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.tint).widgetAccentable()
                    }
                    .accessibilityLabel("New Task")
                }
            }
        }

        private var weekday: some View {
            Text(day.startDate(in: .current), format: .dateTime.weekday(.abbreviated))
                .font(.caption.weight(.semibold)).foregroundStyle(.tint).textCase(.uppercase).widgetAccentable()
        }
    }

    /// An all-day event (or an Anytime task on the small sizes' left column) as one tinted line.
    private struct AllDayChip: View {
        let item: AgendaItem

        var body: some View {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 12)
                Text(item.title).font(.caption).lineLimit(1)
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
        }

        private var color: Color {
            if case .event(let event, _) = item.kind { Color(hex: event.colorHex) ?? .gray } else { .accentColor }
        }
    }

    /// Dated tasks without a time.
    private struct AnytimeList: View {
        let items: [AgendaItem]
        let more: Int
        let entry: TimelineWidgetEntry

        var body: some View {
            if !items.isEmpty || more > 0 {
                VStack(alignment: .leading, spacing: 0) {
                    Text(items.contains { $0.day < entry.day.day } ? "Still to do" : "Anytime")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(items) { item in
                        TimelineItemRow(
                            item: item, entry: entry,
                            metrics: TimelineRowMetrics(
                                rowHeight: 22, gapHeight: 0, timeWidth: 0, titleFont: .subheadline))
                    }
                    if more > 0 {
                        Text("+\(more) more").font(.caption).foregroundStyle(.secondary).padding(.leading, 22)
                    }
                }
            }
        }
    }

    private struct AnytimeCount: View {
        let overdue: Int
        let anytime: Int

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                if overdue > 0 {
                    Label("\(overdue) overdue", systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.danger)
                }
                if anytime > 0 {
                    Label("\(anytime) anytime", systemImage: "tray").foregroundStyle(.secondary)
                }
            }
            .font(.caption2)
        }
    }

    private struct CalendarHint: View {
        var body: some View {
            Label("Open Dayline's Agenda to show calendar events", systemImage: "calendar.badge.exclamationmark")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    extension AgendaItem {
        fileprivate var isDoneTask: Bool {
            if case .task(let task) = kind { task.isCompleted } else { false }
        }
    }

    #Preview("Timeline", as: .systemSmall) {
        TimelineWidget()
    } timeline: {
        TimelineWidgetEntry.placeholder(.now)
    }

    #Preview("Timeline", as: .systemMedium) {
        TimelineWidget()
    } timeline: {
        TimelineWidgetEntry.placeholder(.now)
    }

    #Preview("Timeline", as: .systemLarge) {
        TimelineWidget()
    } timeline: {
        TimelineWidgetEntry.placeholder(.now)
    }

#endif
