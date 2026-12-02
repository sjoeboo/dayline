#if os(macOS)
    import AppKit
    import DaylineCore
    import DaylineParsing

    /// The Services menu's "Add to Dayline" (D39): selected text in any app becomes a task, parsed like Quick Add.
    @MainActor
    final class ServicesProvider: NSObject {
        private let services: AppServices
        private let appState: AppState

        init(services: AppServices, appState: AppState) {
            self.services = services
            self.appState = appState
        }

        @objc func addToDayline(
            _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
        ) {
            guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else {
                error.pointee = "There was no text to add." as NSString
                return
            }
            let settings = services.settings()
            var context = appState.parserContext()
            context.dayEndsAtHour = settings.dayEndsAtHour
            _ = try? AddTaskAction.add(
                String(text.prefix(500)), context: context, tasks: services.tasks, organization: services.organization,
                settings: settings)
        }
    }
#endif
