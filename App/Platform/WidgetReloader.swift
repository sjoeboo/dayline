import Foundation
import SwiftData
import WidgetKit

/// Reloads widget timelines after the app saves (debounced), so a completed or added task shows up right away.
/// Sync imports reload too (DaylineApp), and widgets refresh themselves at the logical-day boundary.
@MainActor
final class WidgetReloader {
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?

    init(context: ModelContext) {
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: .main)
        {
            [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
    }

    private func schedule() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
