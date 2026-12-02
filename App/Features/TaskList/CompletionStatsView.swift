import Charts
import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// The summary at the top of Completed (D36): today, this week, the streak, the last two weeks as bars, and the
/// repeating tasks done most often.
struct CompletionStatsView: View {
    /// The last year only: enough for the chart, habits and streaks, without materialising all history (m1).
    @Query private var completions: [Completion]
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings

    init() {
        _completions = Query(CompletionStats.descriptor(since: AppClock.now().addingTimeInterval(-366 * 86_400)))
    }

    /// All-time total, counted rather than fetched.
    private var allTime: Int { (try? services.context.fetchCount(FetchDescriptor<Completion>())) ?? 0 }

    private var stats: CompletionStats {
        CompletionStats(
            completions.map(CompletionSnapshot.init), today: appState.today, calendar: appState.calendar,
            dayEndsAtHour: settings.settings.dayEndsAtHour)
    }

    var body: some View {
        let stats = stats
        VStack(alignment: .leading, spacing: 14) {
            // Three tiles where there's room; one line in a narrow column (the Mac's list column).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    tile("Today", value: stats.today)
                    tile("This Week", value: stats.thisWeek)
                    tile("Streak", value: stats.currentStreak, unit: stats.currentStreak == 1 ? "day" : "days")
                }
                .frame(minWidth: 300)
                Text(
                    "**\(stats.today)** today · **\(stats.thisWeek)** this week · **\(stats.currentStreak)**-day streak"
                )
                .font(.callout)
            }
            Chart(stats.recentDays) { day in
                BarMark(
                    x: .value("Day", day.day.startDate(in: appState.calendar), unit: .day),
                    y: .value("Completed", day.count)
                )
                .foregroundStyle(day.day == appState.today ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.45)))
                .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3))
            }
            .chartYScale(domain: 0...max(stats.recentDays.map(\.count).max() ?? 0, 2))
            .frame(height: 110)
            .accessibilityLabel("Completed per day, last two weeks")
            if !stats.habits.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Repeating tasks, last two weeks").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(stats.habits.prefix(3)) { habit in
                        HStack {
                            Image(systemName: "repeat").foregroundStyle(.tint).accessibilityHidden(true)
                            Text(habit.title).lineLimit(1)
                            Spacer()
                            Text(habit.count == 1 ? "1 time" : "\(habit.count) times")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if stats.bestStreak > stats.currentStreak, stats.bestStreak > 1 {
                Text("Best streak: \(stats.bestStreak) days · \(allTime) completed in all")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if allTime > 0 {
                Text("\(allTime) completed in all").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func tile(_ title: LocalizedStringKey, value: Int, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(value)").font(.title2.weight(.semibold)).monospacedDigit()
                if let unit { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
