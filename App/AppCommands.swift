import DaylineCore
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

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Task") { appState?.isQuickAddPresented = true }
                .keyboardShortcut("n")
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
            Button("Schedule…") {
                if let ids = appState?.selectedTaskIDs, !ids.isEmpty {
                    appState?.scheduleRequest = ScheduleRequest(taskIDs: ids)
                }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(appState?.selectedTaskIDs.isEmpty ?? true)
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
