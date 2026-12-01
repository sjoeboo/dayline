import AppIntents

/// Siri and Shortcuts phrases (PROJECT.md §5.10).
struct DaylineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: ["Add a task in \(.applicationName)", "Add to \(.applicationName)"],
            shortTitle: "Add Task", systemImageName: "plus.circle")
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
