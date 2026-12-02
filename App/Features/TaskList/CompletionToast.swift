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
    }

    private func toastView(_ toast: CompletionToast) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(toast.message)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Undo") { withAnimation { services.undoCompletion(toast) } }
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
        .accessibilityAction(named: "Undo") { services.undoCompletion(toast) }
    }
}

extension View {
    func completionToast() -> some View { modifier(CompletionToastOverlay()) }
}
