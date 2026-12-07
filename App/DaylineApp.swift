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
    @State private var sync: SyncController
    @State private var calendarService = CalendarService()
    @State private var notifications: NotificationScheduler
    private let widgetReloader: WidgetReloader
    /// Open tasks and lists in Spotlight (D45); nil for a throwaway in-memory store.
    private let spotlightIndexer: SpotlightIndexer?
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
        /// The global Quick Add shortcut and its floating panel (D38).
        private let quickAddPanel: QuickAddPanelController
        private let menuBarToday: MenuBarToday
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
        let service = SettingsStore.syncService
        let (container, storage) = Self.makeContainer(service: service, iCloudContainer: iCloudContainer)
        let appState = AppState()
        let settings = SettingsStore(useICloud: service == .iCloud && iCloudContainer != nil)
        let services = AppServices(context: container.mainContext, appState: appState, settings: settings)
        let sync = SyncController(
            service: service,
            iCloud: CloudKitSyncBackend(isCloudBacked: storage == .cloudKit, containerIdentifier: iCloudContainer),
            server: ServerSyncBackend(
                isActive: service == .server && storage != .inMemory, context: container.mainContext,
                now: { appState.now() }, settings: { settings.syncedValues }))
        sync.server.applySettings = { settings.apply(synced: $0) }
        self.container = container
        SharedStore.register(container)
        widgetReloader = WidgetReloader(context: container.mainContext)
        spotlightIndexer = storage == .inMemory ? nil : SpotlightIndexer(context: container.mainContext)
        _appState = State(initialValue: appState)
        _settings = State(initialValue: settings)
        _services = State(initialValue: services)
        _sync = State(initialValue: sync)
        let notifications = NotificationScheduler(services: services, settings: settings)
        _notifications = State(initialValue: notifications)
        settings.onChange = { notifications.scheduleReconcile() }

        // Duplicates can arrive from other devices at any time; merge on launch and after every import (D28).
        services.dedupe()
        sync.onRemoteChanges = {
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
            menuBarToday = MenuBarToday(appState: appState, context: services.context)
            servicesProvider = ServicesProvider(services: services, appState: appState)
        #endif
        settings.onChange = {
            notifyAppState()
            appState.refreshToday()
            sync.server.settingsChanged()
            #if os(macOS)
                quickAddPanel.apply()
            #endif
        }
        #if DEBUG
            if SyncProbe.isActive {
                SyncProbe.runLaunchCommands(services: services, settings: settings)
                let merged = sync.onRemoteChanges
                sync.onRemoteChanges = {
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
        WindowGroup(id: MainWindow.id) {
            RootView()
                // A theme change rebuilds the window's views so every color re-resolves (D50). Navigation lives in
                // AppState, so the selection survives; Settings is presented above this on iOS, so it stays open.
                .id(settings.settings.themes)
                #if os(iOS)
                    .sheet(isPresented: $appState.isSettingsPresented) { SettingsView().sheetGrabber() }
                #endif
                .environment(appState)
                .environment(services)
                .environment(settings)
                .environment(sync)
                .environment(calendarService)
                .environment(notifications)
                .preferredColorScheme(settings.settings.appearance.colorScheme)
                .tint(Color.daylineAccent(settings.settings.accentColor))
                #if os(macOS)
                    .task {
                        NSApp.servicesProvider = servicesProvider
                        NSUpdateDynamicServices()
                    }
                #endif
                .onOpenURL { url in
                    if let link = DeepLink(url: url) { services.open(link) }
                }
                .task { sync.requestSync() }
        }
        .modelContainer(container)
        .commands { AppCommands() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: sync.requestSync()
            #if os(iOS)
                case .background: BackgroundSync.schedule()
            #endif
            default: break
            }
        }
        #if os(iOS)
            .backgroundTask(.appRefresh(BackgroundSync.identifier)) {
                await sync.server.syncNow()
                await BackgroundSync.schedule()
            }
        #endif

        // A list in its own window (D40): "Open in New Window" in a list's menu.
        WindowGroup("List", id: ListWindow.sceneID, for: UUID.self) { $listID in
            if let listID {
                ListWindow(listID: listID, context: container.mainContext)
                    .id(settings.settings.themes)
                    .environment(settings)
                    .environment(sync)
                    .environment(calendarService)
                    .environment(notifications)
                    .preferredColorScheme(settings.settings.appearance.colorScheme)
                    .tint(Color.daylineAccent(settings.settings.accentColor))
            }
        }
        .modelContainer(container)

        #if os(macOS)
            Settings {
                SettingsView()
                    .environment(appState)
                    .environment(services)
                    .environment(settings)
                    .environment(sync)
                    .environment(calendarService)
                    .environment(notifications)
                    .modelContainer(container)
            }

            // The menu bar icon (D51): one scene per click action, so each gets its own style; at most one is shown.
            MenuBarExtra(isInserted: menuBarIcon(.quickAdd)) {
                MenuBarQuickAdd()
                    .environment(appState)
                    .environment(services)
                    .environment(settings)
                    .modelContainer(container)
                    .preferredColorScheme(settings.settings.appearance.colorScheme)
                    .tint(Color.daylineAccent(settings.settings.accentColor))
            } label: {
                Label("Dayline", systemImage: Self.menuBarSymbol)
            }
            .menuBarExtraStyle(.window)

            MenuBarExtra(isInserted: menuBarIcon(.today)) {
                MenuBarTodayMenu(model: menuBarToday) { quickAddPanel.show() }
                    .environment(services)
            } label: {
                Label("Dayline", systemImage: Self.menuBarSymbol)
            }
            .menuBarExtraStyle(.menu)
        #endif
    }

    #if os(macOS)
        private static let menuBarSymbol = "checkmark.circle"

        /// Shown when the icon is on and `action` is the chosen click. Read-only: SwiftUI writes `false` into these
        /// bindings on scene updates (for the shown extra too, when the app becomes active), and acting on that either
        /// hid the icon or, since writing `settings` re-runs this body, looped until the stack overflowed. The icon is
        /// turned off in Settings → General.
        private func menuBarIcon(_ action: MenuBarAction) -> Binding<Bool> {
            Binding(
                get: { settings.settings.showMenuBarIcon && settings.settings.menuBarAction == action },
                set: { _ in })
        }
    #endif

    /// CloudKit-backed store in the app group; falls back to local-only, then in-memory, so the app always launches.
    /// Launch arguments: `-DaylineLocalOnly` (no sync) and `-DaylineInMemory` (throwaway store, for UI tests). The
    /// sync service (device-local, read at launch) opens the same store without CloudKit for the server or none.
    private static func makeContainer(
        service: SyncService, iCloudContainer: String?
    ) -> (ModelContainer, ModelContainerFactory.Storage) {
        let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Storage")
        let arguments = ProcessInfo.processInfo.arguments
        let appGroup = Bundle.main.object(forInfoDictionaryKey: "DaylineAppGroup") as? String

        var attempts: [ModelContainerFactory.Storage] = [.cloudKit, .localOnly, .inMemory]
        if arguments.contains("-DaylineLocalOnly") || service != .iCloud || iCloudContainer == nil {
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
