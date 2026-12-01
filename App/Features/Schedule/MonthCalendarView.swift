import DaylineCore
import DaylineRecurrence
import SwiftUI

/// The picker's compact month grid (PROJECT.md §5.3): today ring, selected fill, weekend tint, week start from the
/// calendar. Arrows or a horizontal swipe page months. With keyboard focus, the arrow keys move the selected day,
/// Page Up/Down move a month, and Return confirms.
struct MonthCalendarView: View {
    let selection: LocalDay?
    @Binding var month: CalendarMonth
    let today: LocalDay
    let calendar: Calendar
    let onSelect: (LocalDay) -> Void
    var onConfirm: () -> Void = {}

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 6) {
            header
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    ForEach(CalendarMonth.weekdayColumns(firstWeekday: calendar.firstWeekday), id: \.self) { weekday in
                        Text(calendar.veryShortStandaloneWeekdaySymbols[weekday.rawValue - 1])
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(month.weeks(firstWeekday: calendar.firstWeekday), id: \.first) { week in
                    GridRow {
                        ForEach(week, id: \.self) { day in
                            DayCell(
                                day: day, inMonth: month.contains(day), isToday: day == today,
                                isSelected: day == selection, isWeekend: isWeekend(day),
                                label: accessibilityLabel(day)
                            ) { onSelect(day) }
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                withAnimation(.snappy) { month = month.adding(months: value.translation.width < 0 ? 1 : -1) }
            }
        )
        #if os(macOS)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.accentColor.opacity(isFocused ? 0.5 : 0), lineWidth: 2)
                .padding(-4)
                .allowsHitTesting(false)
            }
            .onAppear { isFocused = true }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .return]) { press in
                handle(press.key)
            }
        #endif
        .onChange(of: selection) { _, day in
            if let day, !month.contains(day) { month = CalendarMonth(containing: day) }
        }
    }

    private var header: some View {
        HStack {
            Text(month.firstDay.startDate(in: calendar).formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .contentTransition(.numericText())
            Spacer()
            Button("Previous Month", systemImage: "chevron.left") { month = month.adding(months: -1) }
            Button("This Month", systemImage: "circle.fill") { month = CalendarMonth(containing: today) }
                .imageScale(.small)
                .disabled(month == CalendarMonth(containing: today))
            Button("Next Month", systemImage: "chevron.right") { month = month.adding(months: 1) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private func isWeekend(_ day: LocalDay) -> Bool {
        calendar.isDateInWeekend(day.startDate(in: calendar))
    }

    private func accessibilityLabel(_ day: LocalDay) -> String {
        let text = day.startDate(in: calendar).formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        return day == today ? String(localized: "Today, \(text)") : text
    }

    private func handle(_ key: KeyEquivalent) -> KeyPress.Result {
        if key == .return {
            onConfirm()
            return .handled
        }
        let base = selection ?? today
        let next: LocalDay
        switch key {
        case .leftArrow: next = base.adding(days: -1)
        case .rightArrow: next = base.adding(days: 1)
        case .upArrow: next = base.adding(days: -7)
        case .downArrow: next = base.adding(days: 7)
        case .pageUp: next = base.adding(months: -1)
        case .pageDown: next = base.adding(months: 1)
        default: return .ignored
        }
        onSelect(next)
        month = CalendarMonth(containing: next)
        return .handled
    }
}

private struct DayCell: View {
    let day: LocalDay
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let isWeekend: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(day.day)")
                .font(.callout.monospacedDigit().weight(isToday || isSelected ? .semibold : .regular))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background {
                    if isSelected {
                        Circle().fill(Color.accentColor).frame(width: 32, height: 32)
                    } else if isToday {
                        Circle().strokeBorder(Color.accentColor, lineWidth: 1.5).frame(width: 32, height: 32)
                    }
                }
                .background {
                    if isWeekend {
                        RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foreground: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(.white) }
        if isToday { return AnyShapeStyle(Color.accentColor) }
        if !inMonth { return AnyShapeStyle(.tertiary) }
        return AnyShapeStyle(.primary)
    }
}
