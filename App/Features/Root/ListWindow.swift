import DaylineCore
import SwiftData
import SwiftUI

/// A list in its own window (Mac and iPad, D40). It has its own navigation state and services, so selection and
/// search are independent of other windows, while the store, settings (the list's sort among them, D43) and sync are
/// shared. The window restores to the same list.
struct ListWindow: View {
    static let sceneID = "list"
    let listID: UUID
    let context: ModelContext
    @Environment(SettingsStore.self) private var settings
    @State private var appState = AppState()
    @State private var services: AppServices?

    var body: some View {
        Group {
            if let services {
                content.environment(services)
            } else {
                Color.clear
            }
        }
        .environment(appState)
        .onAppear {
            appState.selection = .list(listID)
            if services == nil { services = AppServices(context: context, appState: appState, settings: settings) }
        }
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var appState = appState
        NavigationSplitView {
            TaskListView(selection: .list(listID))
                .navigationSplitViewColumnWidth(min: 280, ideal: 340)
        } detail: {
            TaskDetailColumn()
        }
        .sheet(isPresented: $appState.isQuickAddPresented) { QuickAddSheet().sheetGrabber() }
        .sheet(item: $appState.organizationEditor) { OrganizationEditor(request: $0).sheetGrabber() }
        .focusedSceneValue(\.appState, appState)
        .modifier(FocusedServices(services: services))
    }
}

private struct FocusedServices: ViewModifier {
    let services: AppServices?
    func body(content: Content) -> some View {
        content.focusedSceneValue(\.appServices, services)
    }
}
