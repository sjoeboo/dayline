import SwiftUI

/// Placeholder shell. Prompt 05 replaces this with the real sidebar and smart lists.
struct RootView: View {
    var body: some View {
        NavigationSplitView {
            List {
                Label("Inbox", systemImage: "tray")
            }
            .navigationTitle("Dayline")
        } detail: {
            ContentUnavailableView("Dayline", systemImage: "checklist", description: Text("Nothing here yet."))
        }
    }
}

#Preview {
    RootView()
}
