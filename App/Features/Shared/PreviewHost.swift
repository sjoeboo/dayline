import DaylineCore
import SwiftData
import SwiftUI

/// Wraps a preview in an in-memory store (optionally seeded with `PreviewData`) and the app environment.
struct PreviewHost<Content: View>: View {
    @State private var container: ModelContainer
    @State private var appState: AppState
    @State private var services: AppServices
    @State private var settings: SettingsStore
    private let content: Content

    init(seeded: Bool = true, @ViewBuilder content: () -> Content) {
        let container =
            seeded
            ? try! PreviewData.container(now: Date(), calendar: .autoupdatingCurrent)
            : try! ModelContainerFactory.inMemory()
        let appState = AppState()
        let settings = SettingsStore(defaults: UserDefaults(suiteName: "preview") ?? .standard, useICloud: false)
        _container = State(initialValue: container)
        _appState = State(initialValue: appState)
        _settings = State(initialValue: settings)
        _services = State(
            initialValue: AppServices(context: container.mainContext, appState: appState, settings: settings))
        self.content = content()
    }

    var body: some View {
        content
            .environment(appState)
            .environment(services)
            .environment(settings)
            .environment(
                SyncController(
                    service: .off, iCloud: CloudKitSyncBackend(isCloudBacked: false, containerIdentifier: nil),
                    server: ServerSyncBackend(
                        isActive: false, context: container.mainContext, now: { .now }, settings: { [:] }))
            )
            .environment(CalendarService())
            .environment(NotificationScheduler(services: services, settings: settings))
            .modelContainer(container)
    }
}
