import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI
import WidgetKit
import os

@main
struct DaylineApp: App {
    private let container: ModelContainer
    @State private var appState: AppState
    @State private var services: AppServices
    @State private var settings: SettingsStore
    @State private var syncBackend: CloudKitSyncBackend
    @State private var calendarService = CalendarService()
    @State private var notifications: NotificationScheduler
    private let widgetReloader: WidgetReloader
    /// Open tasks and lists in Spotlight (D45); nil for a throwaway in-memory store.
    private let spotlightIndexer: SpotlightIndexer?
    #if os(macOS)
        /// The global Quick Add shortcut and its floating panel (D38).
        private let quickAddPanel: QuickAddPanelController
        /// Services menu → Add to Dayline (D39); handed to `NSApp` once the app is running.
        private let servicesProvider: ServicesProvider
    #endif

    init() {
        // nil when the build has no iCloud entitlements (NoSigning.xcconfig): never touch CloudKit then.
        let iCloudContainer =
            (Bundle.main.object(forInfoDictionaryKey: "DaylineCloudKitEnabled") as? String) == "YES"
            ? Bundle.main.object(forInfoDictionaryKey: "DaylineICloudContainer") as? String : nil
        #if DEBUG
            CloudKitSchema.initializeIfRequested(containerIdentifier: iCloudContainer)
        #endif
        let (container, storage) = Self.makeContainer(iCloudContainer: iCloudContainer)
        let appState = AppState()
        let settings = SettingsStore(useICloud: SettingsStore.isICloudSyncEnabled && iCloudContainer != nil)
        let services = AppServices(context: container.mainContext, appState: appState, settings: settings)
        let syncBackend = CloudKitSyncBackend(isCloudBacked: storage == .cloudKit, containerIdentifier: iCloudContainer)
        self.container = container
        SharedStore.register(container)
        widgetReloader = WidgetReloader(context: container.mainContext)
        spotlightIndexer = storage == .inMemory ? nil : SpotlightIndexer(context: container.mainContext)
        _appState = State(initialValue: appState)
        _settings = State(initialValue: settings)
        _services = State(initialValue: services)
        _syncBackend = State(initialValue: syncBackend)
        let notifications = NotificationScheduler(services: services, settings: settings)
        _notifications = State(initialValue: notifications)
        settings.onChange = { notifications.scheduleReconcile() }

        // Duplicates can arrive from other devices at any time; merge on launch and after every import (D28).
        services.dedupe()
        syncBackend.onRemoteChanges = {
            services.dedupe()
            appState.refreshToday()
            // Another device may have rescheduled the overdue tasks, or new ones arrived.
            services.checkRollover()
            WidgetCenter.shared.reloadAllTimelines()
            NotificationCenter.default.post(name: .daylineRemoteChangesMerged, object: nil)
        }
        settings.onExternalChange = { appState.refreshToday() }
        let notifyAppState = settings.onChange
        #if os(macOS)
            let quickAddPanel = QuickAddPanelController(appState: appState, services: services, settings: settings)
            self.quickAddPanel = quickAddPanel
            servicesProvider = ServicesProvider(services: services, appState: appState)
        #endif
        settings.onChange = {
            notifyAppState()
            appState.refreshToday()
            #if os(macOS)
                quickAddPanel.apply()
            #endif
        }
        #if DEBUG
            if SyncProbe.isActive {
                SyncProbe.runLaunchCommands(services: services, settings: settings)
                let merged = syncBackend.onRemoteChanges
                syncBackend.onRemoteChanges = {
                    merged()
                    SyncProbe.dump(services: services, reason: "import")
                }
            }
        #endif
        #if DEBUG
            // `-DaylineSeedSampleData`: fill an empty store with PreviewData (handy with `-DaylineInMemory`).
            if ProcessInfo.processInfo.arguments.contains("-DaylineSeedSampleData"),
                (try? container.mainContext.fetchCount(FetchDescriptor<TodoTask>())) == 0
            {
                try? PreviewData.seed(container.mainContext, now: Date(), calendar: .autoupdatingCurrent)
            }
            // `-DaylineSeedStress` (with `-DaylineInMemory`): 10,000 tasks in 300 lists, for profiling.
            if ProcessInfo.processInfo.arguments.contains("-DaylineSeedStress"),
                (try? container.mainContext.fetchCount(FetchDescriptor<TodoTask>())) == 0
            {
                try? StressData.seed(container.mainContext, today: appState.today, now: Date())
            }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(services)
                .environment(settings)
                .environment(syncBackend)
                .environment(calendarService)
                .environment(notifications)
                .preferredColorScheme(settings.settings.appearance.colorScheme)
                .tint(Color(dayline: settings.settings.accentColor))
                #if os(macOS)
                    .task {
                        NSApp.servicesProvider = servicesProvider
                        NSUpdateDynamicServices()
                    }
                #endif
                .onOpenURL { url in
                    if let link = DeepLink(url: url) { services.open(link) }
                }
        }
        .modelContainer(container)
        .commands { AppCommands() }

        // A list in its own window (D40): "Open in New Window" in a list's menu.
        WindowGroup("List", id: ListWindow.sceneID, for: UUID.self) { $listID in
            if let listID {
                ListWindow(listID: listID, context: container.mainContext)
                    .environment(settings)
                    .environment(syncBackend)
                    .environment(calendarService)
                    .environment(notifications)
                    .preferredColorScheme(settings.settings.appearance.colorScheme)
                    .tint(Color(dayline: settings.settings.accentColor))
            }
        }
        .modelContainer(container)

        #if os(macOS)
            Settings {
                SettingsView()
                    .environment(appState)
                    .environment(services)
                    .environment(settings)
                    .environment(syncBackend)
                    .environment(calendarService)
                    .environment(notifications)
                    .modelContainer(container)
            }
        #endif
    }

    /// CloudKit-backed store in the app group; falls back to local-only, then in-memory, so the app always launches.
    /// Launch arguments: `-DaylineLocalOnly` (no sync) and `-DaylineInMemory` (throwaway store, for UI tests). The
    /// "iCloud sync" setting (device-local, read at launch) turns CloudKit off.
    private static func makeContainer(iCloudContainer: String?) -> (ModelContainer, ModelContainerFactory.Storage) {
        let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Storage")
        let arguments = ProcessInfo.processInfo.arguments
        let appGroup = Bundle.main.object(forInfoDictionaryKey: "DaylineAppGroup") as? String

        var attempts: [ModelContainerFactory.Storage] = [.cloudKit, .localOnly, .inMemory]
        if arguments.contains("-DaylineLocalOnly") || !SettingsStore.isICloudSyncEnabled || iCloudContainer == nil {
            attempts = [.localOnly, .inMemory]
        }
        if arguments.contains("-DaylineInMemory") { attempts = [.inMemory] }

        for storage in attempts {
            do {
                let container = try ModelContainerFactory.make(
                    storage, appGroupIdentifier: appGroup, cloudKitContainer: iCloudContainer)
                logger.info("Using \(String(describing: storage), privacy: .public) store")
                return (container, storage)
            } catch {
                logger.error(
                    "Could not open \(String(describing: storage), privacy: .public) store: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        fatalError("No usable store, not even in memory")
    }
}

extension AppearancePreference {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
