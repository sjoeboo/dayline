import DaylineCore
import SwiftUI

#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

/// Settings (PROJECT.md §5.12). Prompt 10 adds Sync & Privacy; prompt 15 adds the rest.
struct SettingsView: View {
    var body: some View {
        #if os(macOS)
            TabView {
                Tab("Tasks", systemImage: "checklist") {
                    Form { RolloverSettingsSection() }
                        .formStyle(.grouped)
                }
                Tab("Notifications", systemImage: "bell") {
                    Form { NotificationSettingsSection() }
                        .formStyle(.grouped)
                }
                Tab("Calendars", systemImage: "calendar") {
                    CalendarsSettingsView()
                }
                Tab("Sync & Privacy", systemImage: "icloud") {
                    Form { SyncSettingsSection() }
                        .formStyle(.grouped)
                }
            }
            .frame(width: 520, height: 460)
        #else
            NavigationStack {
                Form {
                    RolloverSettingsSection()
                    NotificationSettingsSection()
                    Section {
                        NavigationLink {
                            CalendarsSettingsView()
                        } label: {
                            Label("Calendars", systemImage: "calendar")
                        }
                    }
                    SyncSettingsSection()
                }
                .navigationTitle("Settings")
            }
        #endif
    }
}

/// Reminders (§5.9): on/off for this device, default reminders, the all-day time.
struct NotificationSettingsSection: View {
    @Environment(SettingsStore.self) private var store
    @Environment(NotificationScheduler.self) private var scheduler
    @AppStorage(SettingsKey.notificationsEnabled) private var enabledHere = true

    var body: some View {
        @Bindable var store = store
        Section {
            Toggle("Reminders on This Device", isOn: $enabledHere)
                .onChange(of: enabledHere) { scheduler.scheduleReconcile(after: .zero) }
            Toggle("Remind at the Due Time", isOn: $store.settings.notifications.remindAtDueTime)
            Toggle("Remind About All-Day Tasks", isOn: $store.settings.notifications.remindAllDayTasks)
            DatePicker("All-Day Reminder Time", selection: allDayTime, displayedComponents: .hourAndMinute)
            NotificationPermissionHint()
        } header: {
            Text("Reminders")
        } footer: {
            Text(
                "Timed tasks remind at their due time unless they have their own reminders. Each device schedules its own."
            )
        }
    }

    private var allDayTime: Binding<Date> {
        Binding(
            get: {
                let minute = store.settings.notifications.allDayReminderMinute
                return Calendar.current.date(from: DateComponents(hour: minute / 60, minute: minute % 60)) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.settings.notifications.allDayReminderMinute = (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
            })
    }
}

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

/// End-of-day rollover (§5.6): on/off, when the day ends, and the sheet's default choice.
struct RolloverSettingsSection: View {
    @Environment(SettingsStore.self) private var store
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var store = store
        Section {
            Toggle("Offer to Reschedule Overdue Tasks", isOn: $store.settings.rolloverEnabled)
            Stepper(value: dayEndsAtHour, in: 0...12) {
                LabeledContent("Day Ends At", value: hourText(store.settings.dayEndsAtHour))
            }
            Picker("Default Choice", selection: $store.settings.rolloverDefault) {
                Text("Today").tag(RolloverDefault.today)
                Text("Tomorrow").tag(RolloverDefault.tomorrow)
                Text("Leave As Is").tag(RolloverDefault.leave)
            }
            .disabled(!store.settings.rolloverEnabled)
        } header: {
            Text("End of Day")
        } footer: {
            Text("After the day ends, the first time you open Dayline it lists unfinished tasks so you can move them.")
        }
    }

    /// Writes through the store and moves the logical day at once.
    private var dayEndsAtHour: Binding<Int> {
        Binding(
            get: { store.settings.dayEndsAtHour },
            set: {
                store.settings.dayEndsAtHour = $0
                appState.refreshToday()
            })
    }

    private func hourText(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// Sync status, the iCloud switch and the Advanced Data Protection explainer (D5, D28).
struct SyncSettingsSection: View {
    @Environment(SyncMonitor.self) private var monitor
    @AppStorage(SettingsKey.iCloudSyncEnabled) private var syncEnabled = true

    var body: some View {
        Section {
            HStack {
                Text("Status")
                Spacer()
                SyncStatusLabel(showsDetail: true)
            }
            if let error = monitor.status.lastError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
            Toggle("iCloud Sync", isOn: $syncEnabled)
                .disabled(!monitor.isAvailable)
            if !monitor.isAvailable {
                Label("This build doesn't include iCloud, so tasks stay on this device.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if syncEnabled != monitor.isCloudBacked {
                Label("Takes effect the next time Dayline opens.", systemImage: "arrow.clockwise")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text(
                "Your tasks sync through your private iCloud database. Turning sync off keeps them on this device only; nothing is deleted from iCloud."
            )
        }

        Section("Privacy") {
            Text(
                "Dayline doesn't add its own encryption. With Advanced Data Protection turned on for your Apple Account, your iCloud data, including Dayline's, is end-to-end encrypted and only your trusted devices can read it."
            )
            .font(.callout)
            Link(
                "About Advanced Data Protection",
                destination: URL(string: "https://support.apple.com/en-us/102651")!)
        }
    }
}

/// "Synced 2 min ago", "Syncing…", "iCloud off" and so on, with an icon.
struct SyncStatusLabel: View {
    var showsDetail = false
    @Environment(SyncMonitor.self) private var monitor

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
