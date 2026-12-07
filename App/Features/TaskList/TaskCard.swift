import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// The card look for task lists (D48): rows sit on rounded cards over a grouped canvas. Custom content, system
/// chrome: the cards are drawn inside the system `List` (row backgrounds and insets), so selection, swipe actions,
/// reordering, context menus and keyboard handling stay the system's.
enum TaskCardStyle {
    #if os(iOS)
        static let canvas = Color.daylineCanvas
        static let card = Color.daylineCard
        static let margin: CGFloat = 16
        /// Close to iOS 26's form sections (task detail, settings), so moving between them feels like one surface.
        static let cornerRadius: CGFloat = 24
    #else
        static let canvas = Color.daylineCanvas
        static let card = Color.daylineCard
        static let margin: CGFloat = 10
        static let cornerRadius: CGFloat = 12
    #endif
    /// Space between cards, split above and below each.
    static let gap: CGFloat = 4
    static let padding: CGFloat = 14

    static func insets(compact: Bool) -> EdgeInsets {
        let vertical = gap + (compact ? 6 : 10)
        return EdgeInsets(
            top: vertical, leading: margin + padding, bottom: vertical, trailing: margin + padding)
    }
}

/// A card behind one row. Selected cards fill with the accent, as system selection does, so the row's text keeps
/// the system's selected styling.
struct TaskCardBackground: View {
    var isSelected = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: TaskCardStyle.cornerRadius, style: .continuous)
        shape
            .fill(isSelected ? selectionFill : AnyShapeStyle(TaskCardStyle.card))
            .overlay {
                // Increase Contrast: an outline, since the card's fill differs only slightly from the canvas.
                if contrast == .increased, !isSelected { shape.strokeBorder(.separator) }
            }
            .shadow(color: .black.opacity(colorScheme == .light && !isSelected ? 0.05 : 0), radius: 2, y: 1)
            .padding(.horizontal, TaskCardStyle.margin)
            .padding(.vertical, TaskCardStyle.gap)
    }

    /// The tint, or under a named theme a darker accent that keeps the selected row's white text readable (D50).
    private var selectionFill: AnyShapeStyle {
        Color.themedSelection(in: colorScheme).map(AnyShapeStyle.init) ?? AnyShapeStyle(.tint)
    }
}

extension View {
    /// Puts a list row on a card.
    func taskCard(isSelected: Bool = false, compact: Bool = false) -> some View {
        listRowBackground(TaskCardBackground(isSelected: isSelected))
            .listRowSeparator(.hidden)
            .listRowInsets(TaskCardStyle.insets(compact: compact))
    }

    /// The canvas behind a list of cards.
    func taskCardCanvas() -> some View {
        #if os(iOS)
            listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(TaskCardStyle.canvas)
        #else
            scrollContentBackground(.hidden)
                .background(TaskCardStyle.canvas)
        #endif
    }
}

/// Done against due, as a ring. Full and checked once everything due is done.
struct TodayRing: View {
    let progress: TodayProgress
    var size: CGFloat = 52
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let width = size * 0.16
        ZStack {
            Circle().stroke(.tint.opacity(TintFill.opacity(0.18, in: colorScheme)), lineWidth: width)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(.tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if progress.isClear {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundStyle(.tint)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Text("\(progress.done)")
                    .font(.system(size: size * 0.32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.5), value: progress)
        .accessibilityHidden(true)
    }
}

/// The top of Today: the date, the ring, and what's left.
struct TodayHeader: View {
    let open: [TodoTask]
    @Query private var completions: [Completion]
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings

    init(open: [TodoTask]) {
        self.open = open
        // Two days back covers any rollover hour; `CompletionStats` picks out the logical day.
        _completions = Query(CompletionStats.descriptor(since: AppClock.now().addingTimeInterval(-2 * 86_400)))
    }

    private var progress: TodayProgress {
        let stats = CompletionStats(
            completions.map(CompletionSnapshot.init), today: appState.today, calendar: appState.calendar,
            dayEndsAtHour: settings.settings.dayEndsAtHour)
        return TodayProgress(open: open, doneToday: stats.today)
    }

    var body: some View {
        let progress = progress
        HStack(spacing: 14) {
            TodayRing(progress: progress)
            VStack(alignment: .leading, spacing: 2) {
                Text(appState.today.startDate(in: appState.calendar), format: dateFormat)
                    .font(.headline)
                Text(summary(progress))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var dateFormat: Date.FormatStyle {
        Date.FormatStyle(calendar: appState.calendar).weekday(.wide).month(.wide).day()
    }

    private func summary(_ progress: TodayProgress) -> String {
        var text = String(localized: "\(progress.done) of \(progress.total) done")
        if progress.plannedMinutes > 0 {
            text += " · " + String(localized: "\(DayTimeline.durationText(minutes: progress.plannedMinutes)) planned")
        }
        return text
    }
}

/// Today with nothing left: a full ring when something was done, otherwise the usual prompt to plan.
struct TodayEmptyState: View {
    @Query private var completions: [Completion]
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings

    init() {
        _completions = Query(CompletionStats.descriptor(since: AppClock.now().addingTimeInterval(-2 * 86_400)))
    }

    private var doneToday: Int {
        CompletionStats(
            completions.map(CompletionSnapshot.init), today: appState.today, calendar: appState.calendar,
            dayEndsAtHour: settings.settings.dayEndsAtHour
        ).today
    }

    var body: some View {
        let done = doneToday
        ContentUnavailableView {
            if done > 0 {
                VStack(spacing: 12) {
                    TodayRing(progress: TodayProgress(done: done, remaining: 0), size: 64)
                    Text("All Done for Today")
                }
            } else {
                Label("Nothing Due Today", systemImage: "sun.max")
            }
        } description: {
            Text(
                done > 0
                    ? "You finished \(done) \(done == 1 ? "task" : "tasks"). Enjoy the calm."
                    : "Enjoy the calm, or pick something to do.")
        } actions: {
            Button("Plan from Upcoming", systemImage: "calendar") { appState.selection = .smart(.upcoming) }
                .buttonStyle(.bordered)
            Button("Check the Inbox", systemImage: "tray") { appState.selection = .smart(.inbox) }
                .buttonStyle(.borderless)
        }
    }
}
