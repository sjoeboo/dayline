import AppIntents

/// Siri and Shortcuts phrases (PROJECT.md §5.10). Each also shows up for the Action button (Settings → Action
/// Button → Shortcut → Dayline) and in Spotlight.
struct DaylineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Siri asks "What's the task?" and the answer goes through the quick-add parser, so "call mom tomorrow
        // at 5 #Family" sets the date, time and list. This is the one to put on the Action button for voice.
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add a task in \(.applicationName)", "Add to \(.applicationName)",
                "Remind me in \(.applicationName)",
            ],
            shortTitle: "Add Task", systemImageName: "plus.circle")
        // Opens the app on Quick Add, for typing.
        AppShortcut(
            intent: NewTaskIntent(),
            phrases: ["New task in \(.applicationName)", "New \(.applicationName) task"],
            shortTitle: "New Task", systemImageName: "square.and.pencil")
        AppShortcut(
            intent: CompleteTaskIntent(),
            phrases: ["Complete a task in \(.applicationName)", "Check off a task in \(.applicationName)"],
            shortTitle: "Complete Task", systemImageName: "checkmark.circle")
        AppShortcut(
            intent: GetTodayTasksIntent(),
            phrases: ["What's on my \(.applicationName) today", "Today in \(.applicationName)"],
            shortTitle: "Today's Tasks", systemImageName: "sun.max")
        AppShortcut(
            intent: OpenListIntent(),
            phrases: ["Open \(\.$list) in \(.applicationName)"],
            shortTitle: "Open List", systemImageName: "list.bullet")
    }
}
