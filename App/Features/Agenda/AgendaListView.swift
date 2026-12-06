import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftUI

/// List mode: chronological, grouped by day, from today forward. Empty days are skipped except Today.
struct AgendaListView: View {
    let days: [AgendaDay]
    @Environment(AppState.self) private var appState

    var body: some View {
        List {
            ForEach(days.filter { !$0.isEmpty || $0.day == appState.today }) { day in
                Section {
                    if day.isEmpty {
                        Text("Nothing scheduled").foregroundStyle(.secondary)
                    }
                    ForEach(day.all) { item in
                        AgendaChip(item: item, compact: false)
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    Text(DueText.day(day.day, today: appState.today, calendar: appState.calendar))
                        .foregroundStyle(day.day == appState.today ? Color.accentColor : .secondary)
                }
                .themedClearRowBackground()
            }
        }
        .listStyle(.plain)
        .themedBackground()
    }
}

/// Month mode: up to three items per day and "+N more"; tapping a day opens it in Day view.
struct MonthAgendaView: View {
    @Environment(AppServices.self) private var services
    let days: [AgendaDay]
    let onOpenDay: (LocalDay) -> Void
    @Environment(AppState.self) private var appState

    var body: some View {
        let columns = CalendarMonth.weekdayColumns(firstWeekday: appState.calendar.firstWeekday)
        let month = days.count > 7 ? CalendarMonth(containing: days[7].day) : nil
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns, id: \.self) { weekday in
                    Text(appState.calendar.shortStandaloneWeekdaySymbols[weekday.rawValue - 1])
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 4)
            Divider()
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<(days.count / 7), id: \.self) { week in
                    GridRow {
                        ForEach(days[(week * 7)..<(week * 7 + 7)]) { day in
                            MonthCell(day: day, inMonth: month?.contains(day.day) ?? true)
                                .onTapGesture { onOpenDay(day.day) }
                                // A dropped task gets this day (keeping any time it had).
                                .dropDestination(for: String.self) { payloads, _ in
                                    let ids = payloads.compactMap(TaskDrag.taskID)
                                    for id in ids {
                                        guard let task = services.task(withID: id) else { continue }
                                        services.place(
                                            task, on: day.day, minute: task.dueMinute,
                                            durationMinutes: task.durationMinutes)
                                    }
                                    return !ids.isEmpty
                                }
                        }
                    }
                }
            }
        }
    }
}

private struct MonthCell: View {
    let day: AgendaDay
    let inMonth: Bool
    @Environment(AppState.self) private var appState

    var body: some View {
        let isToday = day.day == appState.today
        VStack(alignment: .leading, spacing: 2) {
            Text("\(day.day.day)")
                .font(.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(
                    isToday ? AnyShapeStyle(.white) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary)
                )
                .padding(4)
                .background { if isToday { Circle().fill(Color.accentColor) } }
            ForEach(day.all.prefix(3)) { item in
                MonthItem(item: item)
            }
            if day.all.count > 3 {
                Text("+\(day.all.count - 3) more").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 72)
        .padding(2)
        .overlay { Rectangle().strokeBorder(.separator, lineWidth: 0.5) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct MonthItem: View {
    let item: AgendaItem

    var body: some View {
        let (color, done): (Color, Bool) =
            switch item.kind {
            case .task(let task): (Color(dayline: task.listColorHex) ?? .accentColor, task.isCompleted)
            case .event(let event, let dismissed): (Color(hex: event.colorHex) ?? .gray, dismissed)
            }
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(item.title).lineLimit(1).strikethrough(done)
        }
        .font(.caption2)
        .opacity(done ? 0.5 : 1)
    }
}
