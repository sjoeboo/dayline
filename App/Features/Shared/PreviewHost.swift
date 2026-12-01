import DaylineCore
import SwiftData
import SwiftUI

/// Wraps a preview in an in-memory store (optionally seeded with `PreviewData`) and the app environment.
struct PreviewHost<Content: View>: View {
    @State private var container: ModelContainer
    @State private var appState: AppState
    @State private var services: AppServices
    private let content: Content

    init(seeded: Bool = true, @ViewBuilder content: () -> Content) {
        let container =
            seeded
            ? try! PreviewData.container(now: Date(), calendar: .autoupdatingCurrent)
            : try! ModelContainerFactory.inMemory()
        let appState = AppState()
        _container = State(initialValue: container)
        _appState = State(initialValue: appState)
        _services = State(initialValue: AppServices(context: container.mainContext, appState: appState))
        self.content = content()
    }

    var body: some View {
        content
            .environment(appState)
            .environment(services)
            .modelContainer(container)
    }
}
