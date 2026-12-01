import DaylineCore
import SwiftUI

/// ⌘N (macOS) and "+" (iOS): the quick-add field on its own, focused. Return adds and stays open for the next task;
/// ⌘Return / ⇧Return adds, closes and opens the task.
struct QuickAddSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    /// Fixed when the sheet opens, so navigating underneath doesn't move new tasks.
    @State private var placement = NewTaskPlacement()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("New Task").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            QuickAddField(placement: placement, style: .sheet) {
                task, openDetail in
                guard openDetail else { return }
                appState.selectedTaskID = task.id
                dismiss()
            }
            Text("Try “pay rent every month on the 1st #Home !3”")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .onAppear {
            placement =
                appState.quickAddPlacement
                ?? .for(appState.selection, today: appState.today, settings: settings.settings)
        }
        .padding()
        #if os(macOS)
            .frame(width: 480)
            .frame(minHeight: 180)
        #else
            .presentationDetents([.height(240), .medium])
            .presentationDragIndicator(.visible)
        #endif
    }
}
