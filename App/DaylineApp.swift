import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI
import os

@main
struct DaylineApp: App {
    private let container: ModelContainer
    @State private var appState: AppState
    @State private var services: AppServices
    @State private var settings: SettingsStore

    @AppStorage(AppSettingsKey.appearance) private var appearance: AppearancePreference = .system
    @AppStorage(AppSettingsKey.accentColorHex) private var accentColorHex = ""

    init() {
        let container = Self.makeContainer()
        let appState = AppState()
        let settings = SettingsStore()
        self.container = container
        _appState = State(initialValue: appState)
        _settings = State(initialValue: settings)
        _services = State(
            initialValue: AppServices(context: container.mainContext, appState: appState, settings: settings))
        #if DEBUG
            // `-DaylineSeedSampleData`: fill an empty store with PreviewData (handy with `-DaylineInMemory`).
            if ProcessInfo.processInfo.arguments.contains("-DaylineSeedSampleData"),
                (try? container.mainContext.fetchCount(FetchDescriptor<TodoTask>())) == 0
            {
                try? PreviewData.seed(container.mainContext, now: Date(), calendar: .autoupdatingCurrent)
            }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(services)
                .environment(settings)
                .preferredColorScheme(appearance.colorScheme)
                .tint(Color(hex: accentColorHex))
                .onOpenURL { url in
                    if let link = DeepLink(url: url) { services.open(link) }
                }
        }
        .modelContainer(container)
        .commands { AppCommands() }
    }

    /// CloudKit-backed store in the app group; falls back to local-only, then in-memory, so the app always launches.
    /// Launch arguments: `-DaylineLocalOnly` (no sync) and `-DaylineInMemory` (throwaway store, for UI tests).
    private static func makeContainer() -> ModelContainer {
        let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Storage")
        let arguments = ProcessInfo.processInfo.arguments
        let appGroup = Bundle.main.object(forInfoDictionaryKey: "DaylineAppGroup") as? String

        var attempts: [ModelContainerFactory.Storage] = [.cloudKit, .localOnly, .inMemory]
        if arguments.contains("-DaylineLocalOnly") { attempts = [.localOnly, .inMemory] }
        if arguments.contains("-DaylineInMemory") { attempts = [.inMemory] }

        for storage in attempts {
            do {
                let container = try ModelContainerFactory.make(storage, appGroupIdentifier: appGroup)
                logger.info("Using \(String(describing: storage)) store")
                return container
            } catch {
                logger.error("Could not open \(String(describing: storage)) store: \(error.localizedDescription)")
            }
        }
        fatalError("No usable store, not even in memory")
    }
}

enum AppSettingsKey {
    static let appearance = "appearance"
    static let accentColorHex = "accentColorHex"
    static let dayEndsAtHour = "dayEndsAtHour"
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
