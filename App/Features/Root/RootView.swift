import DaylineCore
import SwiftUI

/// Three columns on Mac and iPad (sidebar, task list, detail); collapses to a stack on iPhone.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var appState = appState
        NavigationSplitView {
            SidebarView()
        } content: {
            if let selection = appState.selection {
                TaskListView(selection: selection)
            } else {
                ContentUnavailableView(
                    "No List Selected", systemImage: "sidebar.left", description: Text("Choose a list in the sidebar."))
            }
        } detail: {
            TaskDetailColumn()
        }
        .sheet(isPresented: $appState.isQuickAddPresented) { QuickAddSheet() }
        .sheet(item: $appState.organizationEditor) { OrganizationEditor(request: $0) }
        .focusedSceneValue(\.appServices, services)
        .focusedSceneValue(\.appState, appState)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { appState.refreshToday() }
        }
        .onChange(of: appState.selection) { appState.selectedTaskID = nil }
    }
}

#Preview("Seeded") {
    PreviewHost { RootView() }
}

#Preview("Empty") {
    PreviewHost(seeded: false) { RootView() }
}
