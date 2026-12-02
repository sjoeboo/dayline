import AppIntents

/// Siri and Shortcuts phrases (PROJECT.md §5.10, D45). Each also shows up for the Action button (Settings → Action
/// Button → Shortcut → Dayline) and in Spotlight. The system allows at most 10; the other intents (priority, tags,
/// Open Task) are still in the Shortcuts app and available to Siri and "Use Model" through their entities.
/// Phrases with `\(\.$list)` need `updateAppShortcutParameters()` when lists change (`SpotlightIndexer` calls it).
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
            intent: GetOverdueTasksIntent(),
            phrases: ["What's overdue in \(.applicationName)", "Overdue tasks in \(.applicationName)"],
            shortTitle: "Overdue", systemImageName: "exclamationmark.circle")
        AppShortcut(
            intent: RescheduleTaskIntent(),
            phrases: ["Reschedule a task in \(.applicationName)", "Move a task to another day in \(.applicationName)"],
            shortTitle: "Reschedule Task", systemImageName: "calendar")
        AppShortcut(
            intent: MoveTaskIntent(),
            phrases: ["Move a task to a list in \(.applicationName)"],
            shortTitle: "Move Task", systemImageName: "folder")
        AppShortcut(
            intent: SearchTasksIntent(),
            phrases: ["Search \(.applicationName)", "Find a task in \(.applicationName)"],
            shortTitle: "Search Tasks", systemImageName: "magnifyingglass")
        AppShortcut(
            intent: GetListTasksIntent(),
            phrases: [
                "What's in \(\.$list) in \(.applicationName)", "What's on my \(\.$list) list in \(.applicationName)",
            ],
            shortTitle: "Tasks in List", systemImageName: "list.bullet.rectangle")
        AppShortcut(
            intent: OpenListIntent(),
            phrases: ["Open \(\.$list) in \(.applicationName)"],
            shortTitle: "Open List", systemImageName: "list.bullet")
    }
}
