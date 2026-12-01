import DaylineCore
import SwiftUI

#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

/// Three columns on Mac and iPad (sidebar, task list, detail); collapses to a stack on iPhone.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var appState = appState
        Group {
            if appState.selection == .agenda {
                // The agenda needs the width: sidebar + agenda, with task details in an inspector.
                NavigationSplitView {
                    SidebarView()
                } detail: {
                    NavigationStack { AgendaView() }
                        .inspector(isPresented: isInspectingTask) { TaskDetailColumn() }
                }
            } else {
                NavigationSplitView {
                    SidebarView()
                } content: {
                    if let selection = appState.selection {
                        TaskListView(selection: selection)
                    } else {
                        ContentUnavailableView(
                            "No List Selected", systemImage: "sidebar.left",
                            description: Text("Choose a list in the sidebar."))
                    }
                } detail: {
                    TaskDetailColumn()
                }
            }
        }
        .sheet(isPresented: $appState.isQuickAddPresented) { QuickAddSheet() }
        .sheet(item: $appState.organizationEditor) { OrganizationEditor(request: $0) }
        .focusedSceneValue(\.appServices, services)
        .focusedSceneValue(\.appState, appState)
        .task { services.checkRollover() }
        // The platform notification, not `scenePhase`: in this split-view hierarchy the phase can stay `inactive`.
        .onReceive(NotificationCenter.default.publisher(for: Self.didBecomeActive)) { _ in
            appState.refreshToday()
            services.checkRollover()
        }
        // The logical day ticked over while the app was open.
        .onChange(of: appState.today) { services.checkRollover() }
        .sheet(isPresented: $appState.isRolloverPresented) {
            if let ids = appState.rolloverTaskIDs {
                RolloverSheet(taskIDs: ids)
            }
        }
        .onChange(of: appState.selection) { appState.selectedTaskID = nil }
    }

    private var isInspectingTask: Binding<Bool> {
        Binding(get: { appState.selectedTaskID != nil }, set: { if !$0 { appState.selectedTaskIDs = [] } })
    }

    #if canImport(UIKit)
        private static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #else
        private static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #endif

}

#Preview("Seeded") {
    PreviewHost { RootView() }
}

#Preview("Empty") {
    PreviewHost(seeded: false) { RootView() }
}
