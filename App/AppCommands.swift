import DaylineCore
import DaylineModels
import Foundation
import SwiftUI

/// The focused window's state and services, for the menu bar (and the iPad keyboard shortcut overlay).
/// Objects rather than closures, so SwiftUI can compare them by identity.
extension FocusedValues {
    @Entry var appServices: AppServices?
    @Entry var appState: AppState?
}

struct AppCommands: Commands {
    @FocusedValue(\.appServices) private var services
    @FocusedValue(\.appState) private var appState

    private var selection: Set<UUID> { appState?.selectedTaskIDs ?? [] }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Task") { appState?.isQuickAddPresented = true }
                .keyboardShortcut("n")
                .disabled(appState == nil)
        }
        CommandMenu("Go") {
            ForEach(Array(SmartList.allCases.enumerated()), id: \.element) { index, list in
                Button(list.title) { appState?.selection = .smart(list) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                    .disabled(appState == nil)
            }
            Button("Agenda") { appState?.selection = .agenda }
                .keyboardShortcut("6", modifiers: [.command, .option])
                .disabled(appState == nil)
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(AgendaMode.allCases.enumerated()), id: \.element) { index, mode in
                Button("Agenda: \(mode.title)") {
                    appState?.selection = .agenda
                    appState?.agendaMode = mode
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .disabled(appState == nil)
            }
            Divider()
        }
        CommandMenu("Task") {
            Button("Complete") { services?.toggleCompletion(selection) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(selection.isEmpty)
            Divider()
            Button("Schedule…") { appState?.scheduleRequest = ScheduleRequest(taskIDs: selection) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(selection.isEmpty)
            Button("Due Today") { services?.schedule(selection, .today) }
                .keyboardShortcut("t", modifiers: [.command, .control])
                .disabled(selection.isEmpty)
            Button("Due Tomorrow") { services?.schedule(selection, .tomorrow) }
                .keyboardShortcut("t", modifiers: [.command, .control, .shift])
                .disabled(selection.isEmpty)
            Button("Next Week") { services?.schedule(selection, .nextWeek) }
                .disabled(selection.isEmpty)
            Button("No Date") { services?.schedule(selection, .noDate) }
                .disabled(selection.isEmpty)
            Divider()
            Menu("Priority") {
                ForEach([Priority.high, .medium, .low, .none], id: \.self) { priority in
                    Button(priority.menuTitle) { services?.setPriority(selection, priority) }
                        .keyboardShortcut(
                            KeyEquivalent(Character("\(priority.rawValue)")), modifiers: [.command, .control])
                }
            }
            .disabled(selection.isEmpty)
            Divider()
            Button("Duplicate") { services?.duplicate(selection) }
                .keyboardShortcut("d")
                .disabled(selection.isEmpty)
            // No ⌘⌫ here: a menu shortcut would beat a focused text field to it. The list handles ⌘⌫ itself.
            Button("Delete", role: .destructive) { services?.delete(selection) }
                .disabled(selection.isEmpty)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { appState?.isSearchPresented = true }
                .keyboardShortcut("f")
                .disabled(appState == nil)
        }
        #if DEBUG
            CommandMenu("Debug") {
                Button("Seed Sample Data") { services?.seedSampleData() }
                    .disabled(services == nil)
                Button("Seed 10,000 Tasks") { services?.seedStressData() }
                    .disabled(services == nil)
                Button("Erase All Data", role: .destructive) { services?.eraseAllData() }
                    .disabled(services == nil)
                Divider()
                Button("Advance Logical Day") { services?.debugAdvanceLogicalDay() }
                    .keyboardShortcut("d", modifiers: [.command, .option])
                    .disabled(services == nil)
            }
        #endif
    }
}

extension Priority {
    fileprivate var menuTitle: String {
        switch self {
        case .high: String(localized: "High")
        case .medium: String(localized: "Medium")
        case .low: String(localized: "Low")
        case .none: String(localized: "None")
        }
    }
}
