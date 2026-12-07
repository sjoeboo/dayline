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
    @Environment(NotificationScheduler.self) private var notifications
    #if os(macOS)
        @Environment(\.openWindow) private var openWindow
    #endif
    /// Device-local (SettingsRegistry); not a synced key, so `@AppStorage` is fine here.
    @AppStorage(SettingsKey.hasSeenOnboarding) private var hasSeenOnboarding = false
    /// Decided once at launch; in-memory runs are UI tests and demos.
    @State private var showsOnboarding =
        !UserDefaults.standard.bool(forKey: SettingsKey.hasSeenOnboarding)
        && !ProcessInfo.processInfo.arguments.contains("-DaylineInMemory")

    var body: some View {
        @Bindable var appState = appState
        Group {
            if appState.selection == .agenda {
                // The agenda needs the width: sidebar + agenda, with task details in an inspector.
                NavigationSplitView {
                    SidebarView()
                } detail: {
                    NavigationStack { AgendaView().completionToast() }
                        .inspector(isPresented: isInspectingTask) {
                            TaskDetailColumn().persistentColumnWidth(.inspector)
                        }
                }
            } else {
                NavigationSplitView {
                    SidebarView()
                } content: {
                    if let selection = appState.selection {
                        TaskListView(selection: selection)
                            .persistentColumnWidth(.taskList)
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
        .sheet(item: $appState.organizationEditor) { OrganizationEditor(request: $0).sheetGrabber() }
        .focusedSceneValue(\.appServices, services)
        .focusedSceneValue(\.appState, appState)
        .task { if !showsOnboarding { services.checkRollover() } }
        #if os(macOS)
            .onAppear { MainWindow.opener = openWindow }
        #endif
        // The platform notification, not `scenePhase`: in this split-view hierarchy the phase can stay `inactive`.
        .onReceive(NotificationCenter.default.publisher(for: Self.didBecomeActive)) { _ in
            appState.refreshToday()
            if !showsOnboarding { services.checkRollover() }
            // The widget, Siri and the share extension change tasks from other processes; catch up on reminders.
            notifications.scheduleReconcile()
        }
        // The logical day ticked over while the app was open.
        .onChange(of: appState.today) { services.checkRollover() }
        .sheet(isPresented: $appState.isRolloverPresented) {
            if let ids = appState.rolloverTaskIDs {
                RolloverSheet(taskIDs: ids)
            }
        }
        // One sheet at a time: the rollover check waits until the welcome cards are closed.
        .sheet(
            isPresented: $showsOnboarding,
            onDismiss: {
                hasSeenOnboarding = true
                services.checkRollover()
            }
        ) {
            OnboardingView {
                hasSeenOnboarding = true
                showsOnboarding = false
            }
            .sheetGrabber()
        }
        .onChange(of: appState.selection) {
            appState.selectionDidChange()
            appState.tagFilter = nil
        }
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
