import DaylineCore
import SwiftUI

#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

/// Shown where reminders are set when the system has notifications turned off for Dayline.
struct NotificationPermissionHint: View {
    @Environment(NotificationScheduler.self) private var scheduler

    var body: some View {
        if scheduler.permission == .denied {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notifications are off for Dayline, so reminders won't appear.")
                    Button("Open Settings") { Self.openSettings() }.buttonStyle(.borderless)
                }
            } icon: {
                Image(systemName: "bell.slash").foregroundStyle(.orange)
            }
            .font(.footnote)
        }
    }

    static func openSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        #else
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        #endif
    }
}

/// "Synced 2 min ago", "Syncing…", "iCloud off" and so on, with an icon.
struct SyncStatusLabel: View {
    var showsDetail = false
    @Environment(CloudKitSyncBackend.self) private var monitor

    /// Ticks once a minute so "Synced 2 min ago" stays current. (A `TimelineView` here stretches inside form rows.)
    @State private var now = Date()

    var body: some View {
        Label {
            Text(text(now: now))
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
                .symbolEffect(.pulse, isActive: monitor.status.state == .syncing)
        }
        .font(showsDetail ? .body : .caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Date()
            }
        }
    }

    private func text(now: Date) -> String {
        let status = monitor.status
        switch status.state {
        case .disabled: return String(localized: "iCloud sync off")
        case .noAccount: return String(localized: "Not signed in to iCloud")
        case .syncing: return String(localized: "Syncing…")
        case .error: return String(localized: "Sync problem")
        case .idle:
            guard let last = status.lastSync else { return String(localized: "Waiting to sync") }
            if now.timeIntervalSince(last) < 60 { return String(localized: "Synced just now") }
            return String(
                localized: "Synced \(last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
        }
    }

    private var symbol: String {
        switch monitor.status.state {
        case .disabled: "icloud.slash"
        case .noAccount: "person.crop.circle.badge.exclamationmark"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .error: "exclamationmark.icloud"
        case .idle: "checkmark.icloud"
        }
    }

    private var tint: Color {
        switch monitor.status.state {
        case .error, .noAccount: .orange
        default: .secondary
        }
    }
}
