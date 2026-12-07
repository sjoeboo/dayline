import DaylineCore
import DaylineModels
import DaylineSync
import SwiftData
import SwiftUI

/// Settings (PROJECT.md §5.12): a tabbed window on macOS, a list of sections on iOS. Every control writes through
/// `SettingsStore`, which decides (via `SettingsRegistry`) whether the value syncs or stays on this device.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(macOS)
            TabView {
                ForEach(SettingsPane.allCases) { pane in
                    // A NavigationLink outside a navigation container is drawn disabled (Calendars → Calendars).
                    Tab(pane.tabTitle, systemImage: pane.symbol) { NavigationStack { pane.form } }
                }
            }
            // Wide enough for every tab: ones that don't fit go to an overflow menu, where SwiftUI shows them disabled.
            .frame(width: 760, height: 520)
        #else
            NavigationStack {
                List(SettingsPane.allCases) { pane in
                    NavigationLink {
                        pane.form.navigationTitle(pane.title)
                    } label: {
                        Label(pane.title, systemImage: pane.symbol)
                    }
                    .themedRowBackground()
                }
                .themedBackground()
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        #endif
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, tasks, rollover, agenda, notifications, appearance, sync, data, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .tasks: String(localized: "Tasks")
        case .rollover: String(localized: "End of Day")
        case .agenda: String(localized: "Agenda & Calendars")
        case .notifications: String(localized: "Reminders")
        case .appearance: String(localized: "Appearance")
        case .sync: String(localized: "Sync & Privacy")
        case .data: String(localized: "Import & Export")
        case .about: String(localized: "About")
        }
    }

    /// The Mac toolbar's label: short, so all nine tabs fit.
    var tabTitle: String {
        switch self {
        case .agenda: String(localized: "Calendars")
        case .sync: String(localized: "Sync")
        case .data: String(localized: "Data")
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .tasks: "checklist"
        case .rollover: "moon"
        case .agenda: "calendar"
        case .notifications: "bell"
        case .appearance: "paintbrush"
        case .sync: "icloud"
        case .data: "arrow.up.arrow.down.circle"
        case .about: "info.circle"
        }
    }

    @ViewBuilder @MainActor
    var form: some View {
        Group {
            switch self {
            case .general: ThemedForm { GeneralSettings() }
            case .tasks: ThemedForm { TaskSettings() }
            case .rollover: ThemedForm { RolloverSettingsSection() }
            case .agenda: AgendaSettings()
            case .notifications: ThemedForm { NotificationSettingsSection() }
            case .appearance: ThemedForm { AppearanceSettings() }
            case .sync: ThemedForm { SyncSettingsSection() }
            case .data: DataSettings()
            case .about: ThemedForm { AboutSettings() }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(SettingsStore.self) private var store
    @Query(filter: #Predicate<TaskList> { !$0.isArchived }, sort: \TaskList.sortOrder) private var lists: [TaskList]

    var body: some View {
        @Bindable var store = store
        Section {
            Picker("Default List", selection: $store.settings.defaultListID) {
                Text("Inbox").tag(UUID?.none)
                ForEach(lists) { Text($0.name).tag(UUID?.some($0.id)) }
            }
        } footer: {
            Text(
                "Where tasks go when you add them from Today, Upcoming, All or the Agenda. Inbox and lists keep their own."
            )
        }
        Section {
            Picker("Start Week On", selection: $store.settings.weekStart) {
                Text("System Setting").tag(0)
                ForEach(1...7, id: \.self) { day in
                    Text(Calendar.current.standaloneWeekdaySymbols[day - 1]).tag(day)
                }
            }
        } footer: {
            Text("Used by the calendar grids, the Agenda week and \"next week\".")
        }
        #if os(macOS)
            Section {
                Picker("Global Quick Add", selection: $store.settings.globalQuickAddShortcut) {
                    ForEach(GlobalShortcut.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } footer: {
                Text("Opens a small Quick Add window from any app while Dayline is running.")
            }
            Section {
                Toggle("Show in Menu Bar", isOn: $store.settings.showMenuBarIcon)
                Picker("Clicking the Icon Shows", selection: $store.settings.menuBarAction) {
                    ForEach(MenuBarAction.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!store.settings.showMenuBarIcon)
            } footer: {
                Text(
                    "Quick Add opens a field under the icon. Today's Tasks lists what's due, with New Task and Open Dayline. Dayline keeps running in the menu bar after you close its windows."
                )
            }
        #endif
        Section {
            Picker("Open To", selection: $store.settings.launchView) {
                Text("Inbox").tag(DaylineSettings.LaunchView.inbox)
                Text("Today").tag(DaylineSettings.LaunchView.today)
                Text("Upcoming").tag(DaylineSettings.LaunchView.upcoming)
                Text("Agenda").tag(DaylineSettings.LaunchView.agenda)
            }
        } footer: {
            Text("What this device shows when Dayline launches.")
        }
    }
}

// MARK: - Tasks

private struct TaskSettings: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Section {
            Picker("Default Priority", selection: $store.settings.defaultPriority) {
                ForEach(Priority.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("Show Completed Tasks", isOn: $store.settings.showCompleted)
        } footer: {
            Text("Completed tasks appear at the bottom of lists. They're always in Completed.")
        }
        Section {
            Picker("When a Task Repeats", selection: $store.settings.resetSubtasksOnRepeat) {
                Text("Reset Subtasks").tag(true)
                Text("Keep Subtask State").tag(false)
            }
            Toggle("Complete Task When All Subtasks Are Done", isOn: $store.settings.autoCompleteParentWhenSubtasksDone)
        } header: {
            Text("Subtasks")
        } footer: {
            Text("Resetting unchecks a repeating task's subtasks each time it moves to its next date.")
        }
    }
}

// MARK: - Agenda & Calendars

private struct AgendaSettings: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ThemedForm {
            Section {
                Stepper(value: $store.settings.defaultDuration, in: 5...240, step: 5) {
                    LabeledContent("Default Duration", value: ScheduleText.duration(store.settings.defaultDuration))
                }
                Toggle("Show Dismissed Events", isOn: $store.settings.showDismissedEvents)
            } footer: {
                Text("Timed tasks without a duration take this long in the Agenda. Dismissed events show dimmed.")
            }
            Section {
                NavigationLink {
                    CalendarsSettingsView()
                } label: {
                    Label("Calendars", systemImage: "calendar")
                }
            } footer: {
                Text("Which calendars appear, chosen separately on each device. Week start is under General.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Rollover

/// End-of-day rollover (§5.6): on/off, when the day ends, and the sheet's default choice.
struct RolloverSettingsSection: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Section {
            Toggle("Offer to Reschedule Overdue Tasks", isOn: $store.settings.rolloverEnabled)
            Picker("Day Ends At", selection: $store.settings.dayEndsAtHour) {
                ForEach(0...12, id: \.self) { Text(hourText($0)).tag($0) }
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
            Text(
                "Your day ends at this hour, not at midnight: at 4:00 AM, staying up until 1:00 still counts as the same day. The first time you open Dayline after it ends, unfinished tasks are listed so you can move them."
            )
        }
    }

    private func hourText(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Reminders

/// Reminders (§5.9): permission, on/off for this device, defaults, the all-day time.
struct NotificationSettingsSection: View {
    @Environment(SettingsStore.self) private var store
    @Environment(NotificationScheduler.self) private var scheduler

    var body: some View {
        @Bindable var store = store
        Section {
            LabeledContent("Permission", value: permissionText)
            NotificationPermissionHint()
            Toggle("Reminders on This Device", isOn: $store.settings.notifications.enabled)
        } footer: {
            Text("Each device schedules its own reminders. Turn them off here to silence just this one.")
        }
        Section {
            Toggle("Remind at the Due Time", isOn: $store.settings.notifications.remindAtDueTime)
            Picker("Default Reminder", selection: $store.settings.notifications.defaultOffset) {
                ForEach(ScheduleDraft.reminderChoices, id: \.self) { Text(ScheduleText.reminder($0)).tag($0) }
            }
            .disabled(!store.settings.notifications.remindAtDueTime && !store.settings.notifications.remindAllDayTasks)
            Toggle("Remind About All-Day Tasks", isOn: $store.settings.notifications.remindAllDayTasks)
            DatePicker("All-Day Reminder Time", selection: allDayTime, displayedComponents: .hourAndMinute)
        } header: {
            Text("Defaults")
        } footer: {
            Text("Used for tasks that don't have reminders of their own. All-day tasks remind at the all-day time.")
        }
        .disabled(!store.settings.notifications.enabled)
    }

    private var permissionText: String {
        switch scheduler.permission {
        case .granted: String(localized: "Allowed")
        case .denied: String(localized: "Off in System Settings")
        case .notDetermined: String(localized: "Asked when you add a reminder")
        case .unknown: "…"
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

// MARK: - Appearance

private struct AppearanceSettings: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Section {
            Picker("Appearance", selection: $store.settings.appearance) {
                Text("System").tag(AppearancePreference.system)
                Text("Light").tag(AppearancePreference.light)
                Text("Dark").tag(AppearancePreference.dark)
            }
            .pickerStyle(.segmented)
        }
        Section {
            Toggle("Separate Light and Dark Themes", isOn: separateThemes)
            if store.settings.darkTheme == nil {
                ThemeChooser(selection: $store.settings.theme, shows: .both)
            }
        } header: {
            Text("Theme")
        } footer: {
            if store.settings.darkTheme == nil {
                Text("Every theme has a light and a dark version; Appearance chooses which.")
            }
        }
        if store.settings.darkTheme != nil {
            Section("Light Theme") {
                ThemeChooser(selection: $store.settings.theme, shows: .light)
            }
            Section {
                ThemeChooser(selection: darkTheme, shows: .dark)
            } header: {
                Text("Dark Theme")
            } footer: {
                Text("Appearance chooses which one is used.")
            }
        }
        Section("Accent Color") {
            AccentChooser(stored: $store.settings.accentColor)
        }
        Section {
            Toggle("Compact Rows", isOn: $store.settings.compactRows)
            Toggle("Show List Color in Rows", isOn: $store.settings.showListColorInRows)
        } footer: {
            Text("Compact rows fit more tasks on screen. Changes apply right away.")
        }
    }

    /// On: the dark theme starts as the current theme, so nothing changes until one is picked. Off: one theme again.
    private var separateThemes: Binding<Bool> {
        Binding(
            get: { store.settings.darkTheme != nil },
            set: { store.settings.darkTheme = $0 ? store.settings.theme : nil })
    }

    private var darkTheme: Binding<DaylineTheme> {
        Binding(
            get: { store.settings.darkTheme ?? store.settings.theme },
            set: { store.settings.darkTheme = $0 })
    }
}

/// The named themes (D50), each previewed in its light and dark variants (or only the one a separate light or dark
/// choice uses). Drawn from the theme data rather than the live colors, so every tile shows its own theme whichever
/// one is active.
private struct ThemeChooser: View {
    enum Shows { case both, light, dark }

    @Binding var selection: DaylineTheme
    let shows: Shows

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
            ForEach(DaylineTheme.allCases) { theme in
                Button {
                    selection = theme
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 0) {
                            if shows != .dark { ThemeSwatch(variant: theme.variant(dark: false), dark: false) }
                            if shows != .light { ThemeSwatch(variant: theme.variant(dark: true), dark: true) }
                        }
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    selection == theme ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator),
                                    lineWidth: selection == theme ? 2.5 : 1)
                        }
                        Text(theme.name).font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.name)
                .accessibilityAddTraits(selection == theme ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Half a theme tile: the canvas, a card, the accent and a few palette colors. `nil` previews the system look.
private struct ThemeSwatch: View {
    let variant: ThemeVariant?
    let dark: Bool

    private func color(_ hex: String?, system: String) -> Color { Color(hex: hex ?? system) ?? .gray }

    var body: some View {
        let entries: [DaylinePalette] = [.red, .orange, .green, .blue]
        ZStack {
            color(variant?.canvas, system: dark ? "#000000" : "#F2F2F7")
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(color(variant?.accent, system: dark ? "#0A84FF" : "#007AFF")).frame(width: 22, height: 6)
                HStack(spacing: 3) {
                    ForEach(entries) { entry in
                        Circle()
                            .fill(color(variant?.palette[entry], system: dark ? entry.darkHex : entry.lightHex))
                            .frame(width: 6, height: 6)
                    }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(color(variant?.card, system: dark ? "#1C1C1E" : "#FFFFFF"), in: .rect(cornerRadius: 5))
            .padding(6)
        }
    }
}

/// System accent plus the palette (same colors as lists, so they read in both appearances).
private struct AccentChooser: View {
    @Binding var stored: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 10) {
            swatch(nil)
            ForEach(DaylinePalette.allCases) { swatch($0) }
        }
        .padding(.vertical, 4)
    }

    private func swatch(_ entry: DaylinePalette?) -> some View {
        let isSelected = entry?.key == stored || (entry == nil && stored.isEmpty)
        return Button {
            stored = entry?.key ?? ""
        } label: {
            Circle()
                .fill(entry.map { Color($0) } ?? Color.daylineAccent("") ?? Color.blue)
                .overlay {
                    if entry == nil { Text("A").font(.caption.bold()).foregroundStyle(.white) }
                }
                .overlay { if isSelected { Circle().strokeBorder(.primary, lineWidth: 2).padding(-4) } }
                .frame(width: 26, height: 26)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry?.name ?? String(localized: "System Accent"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Sync & Privacy

/// Sync status, the sync service (iCloud, Dayline Server or off; D47), the server account, the Advanced Data
/// Protection explainer (D5, D28) and reset. Export and import have their own page (`DataSettings`).
struct SyncSettingsSection: View {
    @Environment(SyncController.self) private var sync
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    /// Device-local and read at launch, so a change shows "takes effect next time".
    @AppStorage(SettingsKey.syncService) private var chosen = SettingsStore.syncService.rawValue
    @State private var resetStep = 0

    private var choice: SyncService { SyncService(rawValue: chosen) ?? .iCloud }

    var body: some View {
        Section {
            HStack {
                Text("Status")
                Spacer()
                SyncStatusLabel(showsDetail: true)
            }
            if let error = sync.active.status.lastError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
            Picker("Sync With", selection: $chosen) {
                Text("iCloud").tag(SyncService.iCloud.rawValue)
                Text("Dayline Server").tag(SyncService.server.rawValue)
                Text("Off").tag(SyncService.off.rawValue)
            }
            if choice == .iCloud, !sync.iCloud.isAvailable {
                Label("This build doesn't include iCloud, so tasks stay on this device.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if choice != sync.service {
                Label("Takes effect the next time Dayline opens.", systemImage: "arrow.clockwise")
                    .font(.footnote)
                    .foregroundStyle(Color.warning)
            }
        } header: {
            Text("Sync")
        } footer: {
            switch choice {
            case .iCloud:
                Text(
                    "Your tasks sync through your private iCloud database. Switching away keeps them on this device; nothing is deleted from iCloud."
                )
            case .server:
                Text("Your tasks sync through a Dayline Server that you or someone you trust runs.")
            case .off:
                Text("Your tasks stay on this device only.")
            }
        }

        if choice == .server { ServerAccountSection() }

        Section("Privacy") {
            if choice == .server {
                Text(
                    "The connection to your server is encrypted, but the server stores your tasks as they are, so whoever runs it can read them. Your calendars never leave your devices."
                )
                .font(.callout)
            } else {
                Text(
                    "Dayline doesn't add its own encryption. With Advanced Data Protection turned on for your Apple Account, your iCloud data, including Dayline's, is end-to-end encrypted and only your trusted devices can read it."
                )
                .font(.callout)
                Link(
                    "About Advanced Data Protection",
                    destination: URL(string: "https://support.apple.com/en-us/102651")!)
            }
        }

        Section {
            Button("Reset Local Data…", role: .destructive) { resetStep = 1 }
                .disabled(sync.isSharingData)
        } footer: {
            if sync.isSharingData {
                Text(
                    sync.service == .server
                        ? "Sign out of your Dayline Server first: while signed in, resetting would delete your tasks on every device."
                        : "Turn off iCloud Sync first: with sync on, resetting would delete your tasks on every device."
                )
            } else {
                Text("Deletes every task, list, folder and tag on this device, and this device's preferences.")
            }
        }
        .confirmationDialog(
            "Reset local data?", isPresented: step(1), titleVisibility: .visible
        ) {
            Button("Continue", role: .destructive) { resetStep = 2 }
        } message: {
            Text("All tasks, lists, folders and tags on this device will be deleted.")
        }
        .confirmationDialog(
            "This can't be undone", isPresented: step(2), titleVisibility: .visible
        ) {
            Button("Delete Everything on This Device", role: .destructive) {
                services.resetLocalData()
                settings.resetDevicePreferences()
                resetStep = 0
            }
        } message: {
            Text("Export first if you might want your tasks back.")
        }
    }

    private func step(_ value: Int) -> Binding<Bool> {
        Binding(get: { resetStep == value }, set: { if !$0, resetStep == value { resetStep = 0 } })
    }
}

/// Sign in to a Dayline Server, or create an account from an invite link (D47).
private struct ServerAccountSection: View {
    @Environment(SyncController.self) private var sync
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var deletePassword = ""

    private var server: ServerSyncBackend { sync.server }
    /// An invite link creates an account instead of signing in.
    private var isInvite: Bool { (try? ServerClient.parse(address))?.inviteCode != nil }

    var body: some View {
        Section {
            if server.isSignedIn, let account = server.account {
                LabeledContent("Server", value: account.host)
                LabeledContent("Account", value: account.username)
                if server.isActive {
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await server.syncNow() }
                    }
                    .disabled(server.status.state == .syncing)
                }
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
                Button("Delete Account…", role: .destructive) {
                    deletePassword = ""
                    error = nil
                    confirmDelete = true
                }
                .disabled(isWorking)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Color.danger)
                }
            } else {
                TextField("Server", text: $address, prompt: Text(verbatim: "https://dayline.example.com"))
                    .textContentType(.URL)
                    #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                TextField("Username", text: $username)
                    .textContentType(.username)
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(isInvite ? .newPassword : .password)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Color.danger)
                }
                Button {
                    signIn()
                } label: {
                    HStack {
                        Text(isInvite ? "Create Account" : "Sign In")
                        if isWorking { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(address.isEmpty || username.isEmpty || password.isEmpty || isWorking)
            }
        } header: {
            Text("Dayline Server")
        } footer: {
            if server.isSignedIn {
                Text("Signing out keeps your tasks on this device.")
            } else {
                Text(
                    "Enter your server's address, or paste an invite link to create an account. Whoever runs the server can make you one."
                )
            }
        }
        .confirmationDialog("Sign out of your Dayline Server?", isPresented: $confirmSignOut, titleVisibility: .visible)
        {
            Button("Sign Out", role: .destructive) { Task { await server.signOut() } }
        } message: {
            Text("Your tasks stay on this device. Changes you make while signed out sync when you sign in again.")
        }
        .alert("Delete your Dayline Server account?", isPresented: $confirmDelete) {
            SecureField("Password", text: $deletePassword)
                .textContentType(.password)
            Button("Delete Account", role: .destructive) { deleteAccount() }
                .disabled(deletePassword.isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This deletes the account and everything stored for it on the server, and signs out its other devices. Tasks on this device stay. This can't be undone."
            )
        }
        .onAppear {
            if address.isEmpty { address = server.lastAddress ?? "" }
            if username.isEmpty { username = server.account?.username ?? "" }
        }
    }

    private func deleteAccount() {
        let password = deletePassword
        deletePassword = ""
        isWorking = true
        error = nil
        Task {
            defer { isWorking = false }
            do {
                try await server.deleteAccount(password: password)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func signIn() {
        isWorking = true
        error = nil
        Task {
            defer { isWorking = false }
            do {
                try await server.signIn(address: address, username: username, password: password)
                password = ""
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - About

private struct AboutSettings: View {
    var body: some View {
        Section {
            LabeledContent("Version", value: Self.version)
            Link("Source on GitHub", destination: URL(string: "https://github.com/sjoeboo/dayline")!)
        }
        Section("License") {
            Text(Self.licenseText)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
        }
        Section {
            Text(Acknowledgements.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Acknowledgements")
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    static var licenseText: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "MIT License" }
        return text
    }
}
