import Foundation

/// Somewhere small preferences live: `UserDefaults` or `NSUbiquitousKeyValueStore` in the app, dictionaries in tests.
public protocol KeyValueStoring: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

/// Preferences synced through iCloud key-value storage (PROJECT.md D16, §5.12) with `UserDefaults` as the local copy.
///
/// Every read comes from the local store, so `@AppStorage` and plain `UserDefaults` readers see synced values. Writes
/// to a synced key go to both stores; external iCloud changes are copied into the local store. Device-local keys
/// never touch iCloud. Without an iCloud store (no entitlement, sync off) this is plain `UserDefaults`.
public final class SyncedSettingsStore {
    /// Preferences that follow the user across devices (`SettingsRegistry`).
    public static var syncedKeys: Set<String> { SettingsRegistry.syncedKeys }

    public let local: KeyValueStoring
    public let cloud: KeyValueStoring?

    public init(local: KeyValueStoring, cloud: KeyValueStoring?) {
        self.local = local
        self.cloud = cloud
    }

    public func object(forKey key: String) -> Any? { local.object(forKey: key) }

    public func set(_ value: Any?, forKey key: String) {
        local.set(value, forKey: key)
        if Self.syncedKeys.contains(key) { cloud?.set(value, forKey: key) }
    }

    /// Copies iCloud's values for `keys` (all synced keys if nil) into the local store. Call on launch and when
    /// iCloud reports external changes. Returns the keys whose local value changed.
    @discardableResult
    public func pullFromCloud(keys: [String]? = nil) -> [String] {
        guard let cloud else { return [] }
        var changed: [String] = []
        for key in keys ?? Array(Self.syncedKeys) where Self.syncedKeys.contains(key) {
            let value = cloud.object(forKey: key)
            guard value != nil, !Self.equal(value, local.object(forKey: key)) else { continue }
            local.set(value, forKey: key)
            changed.append(key)
        }
        return changed.sorted()
    }

    /// Seeds iCloud with local values it doesn't have yet (first launch with sync on).
    public func pushMissingToCloud() {
        guard let cloud else { return }
        for key in Self.syncedKeys where cloud.object(forKey: key) == nil {
            if let value = local.object(forKey: key) { cloud.set(value, forKey: key) }
        }
    }

    private static func equal(_ lhs: Any?, _ rhs: Any?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case (let l as NSObject, let r as NSObject): l.isEqual(r)
        default: false
        }
    }
}

/// Preference keys. Which ones sync is decided in `SettingsRegistry`.
public enum SettingsKey {
    public static let defaultListID = "defaultListID"
    public static let weekStart = "weekStart"
    public static let launchView = "launchView"
    public static let defaultPriority = "defaultPriority"
    public static let showCompleted = "showCompleted"
    public static let viewSorts = "viewSorts"
    public static let autoCompleteParent = "autoCompleteParentWhenSubtasksDone"
    public static let resetSubtasksOnRepeat = "resetSubtasksOnRepeat"
    public static let dayEndsAtHour = "dayEndsAtHour"
    public static let rolloverEnabled = "rolloverEnabled"
    public static let rolloverDefault = "rolloverDefault"
    public static let defaultDuration = "defaultDuration"
    public static let showDismissedEvents = "showDismissedEvents"
    public static let notificationsEnabled = "notificationsEnabled"
    public static let remindAtDueTime = "remindAtDueTime"
    public static let remindAllDayTasks = "remindAllDayTasks"
    public static let allDayReminderMinute = "allDayReminderMinute"
    public static let defaultReminderOffset = "defaultReminderOffset"
    public static let appearance = "appearance"
    public static let accentColorHex = "accentColorHex"
    /// `DaylineTheme` raw value (D50).
    public static let theme = "theme"
    /// `DaylineTheme` raw value for dark appearances; "" = the same as `theme` (D50).
    public static let darkTheme = "darkTheme"
    public static let compactRows = "compactRows"
    public static let showListColorInRows = "showListColorInRows"
    // Device state, not user preferences.
    public static let iCloudSyncEnabled = "iCloudSyncEnabled"
    /// Which sync service this device uses (`SyncService`); read at launch. Replaces `iCloudSyncEnabled` (D47).
    public static let syncService = "syncService"
    /// The Dayline Server this device signed in to (D47). The token is in the keychain, not here.
    public static let serverURL = "serverURL"
    public static let serverUsername = "serverUsername"
    public static let serverUserID = "serverUserID"
    /// This device's node id in sync stamps; made once.
    public static let syncDeviceID = "syncDeviceID"
    public static let sidebarArchivedExpanded = "sidebarArchivedExpanded"
    public static let hiddenCalendarIDs = "hiddenCalendarIDs"
    /// `yyyy-MM-dd` of the last logical day this device checked for rollover (§5.6).
    public static let lastRolloverCheckDay = "lastRolloverCheckDay"
    /// Whether this device has shown the welcome cards (prompt 18).
    public static let hasSeenOnboarding = "hasSeenOnboarding"
    /// macOS global Quick Add shortcut; device-local (it's this Mac's keyboard).
    public static let globalQuickAddShortcut = "globalQuickAddShortcut"
    /// macOS: whether Dayline has an icon in the menu bar; device-local (it's this Mac's menu bar).
    public static let showMenuBarIcon = "showMenuBarIcon"
    /// macOS: what clicking the menu bar icon does (a `MenuBarAction` raw value); device-local.
    public static let menuBarAction = "menuBarAction"
    /// macOS split-view column widths by column name (`[String: Double]`); device-local (it's this Mac's window).
    public static let columnWidths = "columnWidths"
}

/// The choices for the macOS global Quick Add shortcut. A short fixed list rather than a recorder: each is a combo
/// macOS doesn't use by default.
public enum GlobalShortcut: String, CaseIterable, Sendable, Identifiable {
    case off, controlOptionSpace, controlSpace, controlOptionN, optionCommandN

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: "Off"
        case .controlOptionSpace: "⌃⌥Space"
        case .controlSpace: "⌃Space"
        case .controlOptionN: "⌃⌥N"
        case .optionCommandN: "⌥⌘N"
        }
    }
}

/// What clicking Dayline's menu bar icon on the Mac does.
public enum MenuBarAction: String, CaseIterable, Sendable, Identifiable {
    /// A small window under the icon with the Quick Add field.
    case quickAdd
    /// A menu of today's tasks, with New Task and Open Dayline.
    case today

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .quickAdd: "Quick Add"
        case .today: "Today's Tasks"
        }
    }
}

/// Where each preference lives (PROJECT.md §5.12, D16). Synced ones follow the user through iCloud key-value storage;
/// device-local ones describe this device (its calendars, its notification permission, its sync switch, what it
/// opens to).
public enum SettingsRegistry {
    public enum Scope: Sendable { case synced, device }

    public static let scopes: [String: Scope] = [
        SettingsKey.defaultListID: .synced,
        SettingsKey.weekStart: .synced,
        SettingsKey.launchView: .device,
        SettingsKey.defaultPriority: .synced,
        SettingsKey.showCompleted: .synced,
        SettingsKey.viewSorts: .synced,
        SettingsKey.autoCompleteParent: .synced,
        SettingsKey.resetSubtasksOnRepeat: .synced,
        SettingsKey.dayEndsAtHour: .synced,
        SettingsKey.rolloverEnabled: .synced,
        SettingsKey.rolloverDefault: .synced,
        SettingsKey.defaultDuration: .synced,
        SettingsKey.showDismissedEvents: .synced,
        SettingsKey.notificationsEnabled: .device,
        SettingsKey.remindAtDueTime: .synced,
        SettingsKey.remindAllDayTasks: .synced,
        SettingsKey.allDayReminderMinute: .synced,
        SettingsKey.defaultReminderOffset: .synced,
        SettingsKey.appearance: .synced,
        SettingsKey.accentColorHex: .synced,
        SettingsKey.theme: .synced,
        SettingsKey.darkTheme: .synced,
        SettingsKey.compactRows: .synced,
        SettingsKey.showListColorInRows: .synced,
        SettingsKey.iCloudSyncEnabled: .device,
        SettingsKey.syncService: .device,
        SettingsKey.serverURL: .device,
        SettingsKey.serverUsername: .device,
        SettingsKey.serverUserID: .device,
        SettingsKey.syncDeviceID: .device,
        SettingsKey.sidebarArchivedExpanded: .device,
        SettingsKey.hiddenCalendarIDs: .device,
        SettingsKey.lastRolloverCheckDay: .device,
        SettingsKey.hasSeenOnboarding: .device,
        SettingsKey.globalQuickAddShortcut: .device,
        SettingsKey.columnWidths: .device,
        SettingsKey.showMenuBarIcon: .device,
        SettingsKey.menuBarAction: .device,
    ]

    public static var syncedKeys: Set<String> { Set(scopes.filter { $0.value == .synced }.map(\.key)) }
}

/// A dictionary-backed store for tests and previews.
public final class InMemoryKeyValueStore: KeyValueStoring {
    public private(set) var values: [String: Any] = [:]
    public init(_ values: [String: Any] = [:]) { self.values = values }
    public func object(forKey key: String) -> Any? { values[key] }
    public func set(_ value: Any?, forKey key: String) { values[key] = value }
}
