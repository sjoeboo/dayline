#if DEBUG
    import DaylineCore
    import DaylineModels
    import Foundation
    import SwiftData
    import os

    /// Scripted edits for the sync test in docs/SYNC.md, so both devices can be driven without the UI.
    ///
    /// `-DaylineProbe "add:Sync A;rename:Sync A=>Title M;tag:Title M=>errands;list:Trips=>pack;notes:Title M=>hi;delete:Title M"`
    /// runs at launch. With any probe argument, every task is logged (public) at launch and after each import:
    /// `/usr/bin/log show --info --predicate 'subsystem == "dev.dayline.Dayline" AND category == "Probe"'`.
    @MainActor
    enum SyncProbe {
        static let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Probe")
        static var settings: SettingsStore?

        static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("-DaylineProbe") }

        static func runLaunchCommands(services: AppServices, settings: SettingsStore) {
            self.settings = settings
            let arguments = ProcessInfo.processInfo.arguments
            guard let index = arguments.firstIndex(of: "-DaylineProbe"), index + 1 < arguments.count else { return }
            for command in arguments[index + 1].split(separator: ";").map(String.init) where !command.isEmpty {
                run(command, services: services)
            }
            dump(services: services, reason: "launch")
        }

        private static func run(_ command: String, services: AppServices) {
            let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            let argument = parts[1]
            let pair = argument.components(separatedBy: "=>")
            services.perform("Probe \(parts[0])") {
                switch parts[0] {
                case "add":
                    try services.tasks.create(title: argument)
                case "rename":
                    guard pair.count == 2, let task = task(titled: pair[0], services) else { return }
                    try services.tasks.update(task) { $0.title = pair[1] }
                case "notes":
                    guard pair.count == 2, let task = task(titled: pair[0], services) else { return }
                    try services.tasks.update(task) { $0.notesMarkdown = pair[1] }
                case "delete":
                    guard let task = task(titled: argument, services) else { return }
                    try services.tasks.delete(task)
                case "tag":
                    guard pair.count == 2, let task = task(titled: pair[0], services) else { return }
                    try services.tasks.toggleTag(try services.organization.tag(named: pair[1]), on: [task])
                case "setting":
                    // setting:key=value writes through the synced/device split, as the Settings UI does.
                    let parts = argument.components(separatedBy: "=")
                    guard parts.count == 2, let store = settings?.store else { return }
                    let value: Any =
                        switch parts[1] {
                        case "true": true
                        case "false": false
                        default: Int(parts[1]).map { $0 as Any } ?? parts[1]
                        }
                    store.set(value, forKey: parts[0])
                    NSUbiquitousKeyValueStore.default.synchronize()
                case "list":
                    guard pair.count == 2 else { return }
                    let list = try services.organization.createList(name: pair[0])
                    try services.tasks.create(title: pair[1], list: list)
                default:
                    logger.error("Unknown probe command \(command, privacy: .public)")
                }
            }
            logger.notice("Ran \(command, privacy: .public)")
        }

        private static func task(titled title: String, _ services: AppServices) -> TodoTask? {
            try? services.context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.title == title })).first
        }

        static func dump(services: AppServices, reason: String) {
            let context = services.context
            let tasks = (try? context.fetch(FetchDescriptor<TodoTask>(sortBy: [SortDescriptor(\.title)]))) ?? []
            let tags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
            let lists = (try? context.fetch(FetchDescriptor<TaskList>())) ?? []
            let dismissed = ((try? context.fetch(FetchDescriptor<DismissedEvent>())) ?? [])
                .map { "\($0.eventExternalID.prefix(12))…@\($0.occurrenceDay)" }.sorted()
            let lines = tasks.map { task in
                let tagNames = task.orderedTags.map(\.name).joined(separator: ",")
                return
                    "\(task.title) | list=\(task.list?.name ?? "Inbox") | tags=\(tagNames) | notes=\(task.notesMarkdown)"
            }
            if let settings {
                let s = settings.settings
                logger.notice(
                    "SETTINGS dayEndsAtHour=\(s.dayEndsAtHour) notifications=\(s.notifications.enabled) appearance=\(s.appearance.rawValue, privacy: .public)"
                )
            }
            logger.notice(
                """
                DUMP(\(reason, privacy: .public)) tasks=\(tasks.count) lists=\(lists.map(\.name).sorted().joined(separator: ","), privacy: .public) \
                tags=\(tags.map(\.name).sorted().joined(separator: ","), privacy: .public) \
                dismissed=\(dismissed.joined(separator: ","), privacy: .public)
                \(lines.joined(separator: "\n"), privacy: .public)
                """)
        }
    }
#endif
