import DaylineCore
import SwiftUI

/// What the toast shows after tasks are checked off or deleted, and what its Undo restores.
struct CompletionToast: Identifiable, Equatable {
    let id = UUID()
    var undo: [CompletionUndo] = []
    /// Set for a delete instead of `undo`.
    var deleted: [DeletedTask] = []

    var isDeletion: Bool { !deleted.isEmpty }

    var message: String {
        if isDeletion {
            if deleted.count == 1, let title = deleted.first?.title {
                return String(localized: "Deleted “\(title)”")
            }
            return String(localized: "Deleted \(deleted.count) tasks")
        }
        if undo.count == 1, let title = undo.first?.title {
            return String(localized: "Completed “\(title)”")
        }
        return String(localized: "Completed \(undo.count) tasks")
    }

    /// The Edit menu's "Undo …" name.
    var actionName: String { isDeletion ? String(localized: "Delete") : String(localized: "Complete") }
}

/// A bottom toast with Undo, shown for a few seconds after each completion or delete. It also carries the success
/// haptic, so every way of completing (checkbox, swipe, menu, Space) feels the same.
struct CompletionToastOverlay: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The window's: registering here makes ⌘Z (Edit → Undo Complete/Delete) and shake-to-undo reverse it too.
    @Environment(\.undoManager) private var undoManager

    private static let visibleFor = Duration.seconds(4)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = appState.completionToast {
                    toastView(toast)
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .task(id: toast.id) {
                            try? await Task.sleep(for: Self.visibleFor)
                            guard !Task.isCancelled, appState.completionToast?.id == toast.id else { return }
                            withAnimation { appState.completionToast = nil }
                        }
                }
            }
            .animation(.snappy, value: appState.completionToast?.id)
            .sensoryFeedback(.success, trigger: appState.completionToast?.id) { _, new in
                new != nil && appState.completionToast?.isDeletion == false
            }
            .onChange(of: appState.completionToast?.id) { _, new in
                guard new != nil, let toast = appState.completionToast, let undoManager else { return }
                let services = services
                undoManager.registerUndo(withTarget: services) { services in
                    MainActor.assumeIsolated { services.undoToast(toast) }
                }
                undoManager.setActionName(toast.actionName)
            }
    }

    private func toastView(_ toast: CompletionToast) -> some View {
        HStack(spacing: 12) {
            Image(systemName: toast.isDeletion ? "trash.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isDeletion ? Color.secondary : Color.success)
                .accessibilityHidden(true)
            Text(toast.message)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Undo") { withAnimation { undo(toast) } }
                .fontWeight(.semibold)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("completionUndo")
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 440)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo") { undo(toast) }
    }

    /// Through the undo manager when this is the newest undo, so ⌘Z afterwards doesn't run it a second time (which
    /// would delete a later completion record, or restore deleted tasks twice); directly otherwise.
    private func undo(_ toast: CompletionToast) {
        if let undoManager, undoManager.canUndo, undoManager.undoActionName == toast.actionName {
            undoManager.undo()
        } else {
            services.undoToast(toast)
        }
    }
}

extension View {
    func completionToast() -> some View { modifier(CompletionToastOverlay()) }
}
