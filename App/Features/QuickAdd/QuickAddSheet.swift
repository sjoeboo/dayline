import DaylineCore
import SwiftUI

/// ⌘N (macOS) and "+" (iOS): adds one task. Return or Add saves it and closes; ⌘Return / ⇧Return also opens it.
/// Typed text is never dropped silently: while there is some, swipe-to-dismiss is off and Cancel is the way out.
/// (Rapid entry, one after another, is the "New Task" row at the end of each list.)
struct QuickAddSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    /// Fixed when the sheet opens, so navigating underneath doesn't move new tasks.
    @State private var placement = NewTaskPlacement()
    @State private var handle = QuickAddHandle()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("New Task").font(.headline)
                Spacer()
                Button("Add") { handle.submit() }
                    .fontWeight(.semibold)
                    .disabled(!handle.hasText)
                    .accessibilityIdentifier("quickAddSheetAdd")
            }
            QuickAddField(placement: placement, style: .sheet, handle: handle) { task, openDetail in
                if openDetail { appState.selectedTaskID = task.id }
                dismiss()
            }
            Text("Try “pay rent every month on the 1st #Home !3”")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .interactiveDismissDisabled(handle.hasText)
        .onAppear {
            placement =
                appState.quickAddPlacement
                ?? .for(appState.selection, today: appState.today, settings: settings.settings)
        }
        .padding()
        .themedCanvas()
        #if os(macOS)
            .frame(width: 480)
            .frame(minHeight: 210)
        #else
            .presentationDetents([.height(290), .medium])
            .presentationDragIndicator(.visible)
        #endif
    }
}
