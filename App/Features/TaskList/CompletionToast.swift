import DaylineCore
import SwiftUI

/// What the toast shows after tasks are checked off, and what its Undo restores.
struct CompletionToast: Identifiable, Equatable {
    let id = UUID()
    let undo: [CompletionUndo]

    var message: String {
        if undo.count == 1, let title = undo.first?.title {
            return String(localized: "Completed “\(title)”")
        }
        return String(localized: "Completed \(undo.count) tasks")
    }
}

/// A bottom toast with Undo, shown for a few seconds after each completion. It also carries the success haptic, so
/// every way of completing (checkbox, swipe, menu, Space) feels the same.
struct CompletionToastOverlay: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The window's: registering here makes ⌘Z (Edit → Undo Complete) and shake-to-undo reverse a completion too.
    @Environment(\.undoManager) private var undoManager
    private static let actionName = String(localized: "Complete")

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
            .sensoryFeedback(.success, trigger: appState.completionToast?.id) { _, new in new != nil }
            .onChange(of: appState.completionToast?.id) { _, new in
                guard new != nil, let toast = appState.completionToast, let undoManager else { return }
                let services = services
                undoManager.registerUndo(withTarget: services) { services in
                    MainActor.assumeIsolated { services.undoCompletion(toast) }
                }
                undoManager.setActionName(Self.actionName)
            }
    }

    private func toastView(_ toast: CompletionToast) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.success)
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

    /// Through the undo manager when this completion is the newest undo, so ⌘Z afterwards doesn't run it a second
    /// time (which would delete a later completion record); directly otherwise.
    private func undo(_ toast: CompletionToast) {
        if let undoManager, undoManager.canUndo, undoManager.undoActionName == Self.actionName {
            undoManager.undo()
        } else {
            services.undoCompletion(toast)
        }
    }
}

extension View {
    func completionToast() -> some View { modifier(CompletionToastOverlay()) }
}
