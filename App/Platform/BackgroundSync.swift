#if os(iOS)
    import BackgroundTasks

    /// iOS background refresh for Dayline Server sync (D46): the system wakes the app now and then, at its own pace,
    /// and `DaylineApp` syncs. CloudKit needs none of this; it syncs through push.
    @MainActor
    enum BackgroundSync {
        /// Listed under `BGTaskSchedulerPermittedIdentifiers` in project.yml.
        static let identifier = "dayline.server-sync"

        static func schedule() {
            guard SettingsStore.syncService == .server else { return }
            let request = BGAppRefreshTaskRequest(identifier: identifier)
            request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
            try? BGTaskScheduler.shared.submit(request)
        }
    }
#endif
