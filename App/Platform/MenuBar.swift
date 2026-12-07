/// The main `WindowGroup`.
enum MainWindow {
    /// Its scene id. SwiftUI names its windows "main-AppWindow-1", "main-AppWindow-2", ….
    static let id = "main"
}

#if os(macOS)
    import AppKit
    import DaylineCore
    import DaylineModels
    import DaylineRecurrence
    import SwiftData
    import SwiftUI

    extension MainWindow {
        /// Brings the main window forward, opening one if every window was closed (the app keeps running in the
        /// menu bar), then follows `link`.
        @MainActor
        static func show(_ link: DeepLink? = nil, services: AppServices, openWindow: OpenWindowAction) {
            NSApp.activate()
            let windows = NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix(id) == true }
            if let window = windows.first(where: \.isVisible) ?? windows.first(where: \.isMiniaturized) {
                window.deminiaturize(nil)
                window.makeKeyAndOrderFront(nil)
            } else {
                openWindow(id: id)
            }
            if let link { services.open(link) }
        }

        /// `openWindow` as the main window last saw it, for callers outside any view (a notification tap) that may
        /// find every window closed.
        @MainActor static var opener: OpenWindowAction?

        /// `show` for callers outside any view. Without an opener (no main window has appeared yet), just follows
        /// the link in whatever window there is.
        @MainActor
        static func show(_ link: DeepLink, services: AppServices) {
            if let opener { show(link, services: services, openWindow: opener) } else { services.open(link) }
        }
    }

    /// The menu bar icon's Quick Add (D51, `MenuBarAction.quickAdd`): a small window under the icon with the Quick
    /// Add field. Return adds and closes; ⌘Return adds and opens the task in Dayline.
    struct MenuBarQuickAdd: View {
        @Environment(AppServices.self) private var services
        @Environment(SettingsStore.self) private var settings
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                QuickAddField(
                    placement: NewTaskPlacement(priority: settings.settings.defaultPriority), style: .sheet
                ) { task, openDetail in
                    close()
                    if openDetail { MainWindow.show(.task(task.id), services: services, openWindow: openWindow) }
                }
                HStack {
                    Text("Return adds · ⌘Return adds and opens")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Open Dayline") {
                        close()
                        MainWindow.show(services: services, openWindow: openWindow)
                    }
                    .controlSize(.small)
                }
            }
            .padding(14)
            .frame(width: 440)
        }

        /// `dismiss` doesn't close a menu bar extra's window; it's the key window while the field is focused.
        private func close() {
            NSApp.keyWindow?.close()
        }
    }

    /// The menu bar icon's menu (`MenuBarAction.today`): today's open tasks (overdue first), New Task, Open Dayline.
    ///
    /// No `@Query` here: a `.menu` menu bar extra is rendered with the app's scene list, so a query refreshing
    /// during that update (a CloudKit import at launch) re-entered it until the stack ran out. `MenuBarToday` fetches
    /// outside view updates and hands the menu plain values.
    struct MenuBarTodayMenu: View {
        let model: MenuBarToday
        /// Opens the floating Quick Add panel (the global shortcut's).
        let onNewTask: () -> Void
        @Environment(AppServices.self) private var services
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Button("New Task…", action: onNewTask)
                .keyboardShortcut("n")
            Divider()
            Section(model.items.isEmpty ? "Nothing due today" : "Today") {
                ForEach(model.items) { item in
                    Button(item.label) {
                        MainWindow.show(.task(item.id), services: services, openWindow: openWindow)
                    }
                }
                if model.more > 0 {
                    Button("\(model.more) More in Today…") {
                        MainWindow.show(.today, services: services, openWindow: openWindow)
                    }
                }
            }
            Divider()
            Button("Open Dayline") { MainWindow.show(services: services, openWindow: openWindow) }
                .keyboardShortcut("o")
            SettingsLink { Text("Settings…") }
                .keyboardShortcut(",")
            Divider()
            Button("Quit Dayline") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    /// Today's open tasks for the menu bar menu, as plain values. Refetches after saves, merged remote changes and a
    /// new logical day, each time in a later main-actor turn so it never changes state mid-update.
    @MainActor @Observable
    final class MenuBarToday {
        struct Item: Identifiable, Equatable {
            let id: UUID
            let label: String
        }

        private(set) var items: [Item] = []
        /// Tasks due today beyond the ones listed.
        private(set) var more = 0

        /// Enough to be useful without the menu growing past the screen.
        private static let limit = 12

        @ObservationIgnored private let appState: AppState
        @ObservationIgnored private let context: ModelContext
        @ObservationIgnored private var observers: [NSObjectProtocol] = []
        @ObservationIgnored private var pending = false

        init(appState: AppState, context: ModelContext) {
            self.appState = appState
            self.context = context
            let names: [(Notification.Name, AnyObject?)] = [
                (ModelContext.didSave, context), (.daylineRemoteChangesMerged, nil),
            ]
            observers = names.map { name, object in
                NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.scheduleRefresh() }
                }
            }
            scheduleRefresh()
        }

        private func scheduleRefresh() {
            guard !pending else { return }
            pending = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                pending = false
                refresh()
            }
        }

        private func refresh() {
            // Re-armed on every refresh, so a new logical day refetches too.
            let today = withObservationTracking {
                appState.today
            } onChange: { [weak self] in
                Task { @MainActor in self?.scheduleRefresh() }
            }
            let tasks = (try? context.fetch(TaskQueries.today(today))) ?? []
            let newItems = tasks.prefix(Self.limit).map { Item(id: $0.id, label: label(for: $0, today: today)) }
            let newMore = max(tasks.count - Self.limit, 0)
            if newItems != items { items = newItems }
            if newMore != more { more = newMore }
        }

        /// "9:30 AM  Standup", "Overdue · Taxes", or just the title.
        private func label(for task: TodoTask, today: LocalDay) -> String {
            if let day = task.dueLocalDay, day < today {
                return String(localized: "Overdue · \(task.title)")
            }
            if let time = task.dueTime {
                return "\(DueText.time(time, on: today, calendar: appState.calendar))  \(task.title)"
            }
            return task.title
        }
    }
#endif
