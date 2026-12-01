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
    /// Preferences that follow the user across devices.
    public static let syncedKeys: Set<String> = [
        SettingsKey.appearance, SettingsKey.accentColorHex, SettingsKey.dayEndsAtHour, SettingsKey.showCompleted,
        SettingsKey.autoCompleteParent, SettingsKey.resetSubtasksOnRepeat, SettingsKey.weekStart,
        SettingsKey.defaultReminderOffsets, SettingsKey.defaultDuration, SettingsKey.rolloverEnabled,
        SettingsKey.rolloverDefault, SettingsKey.remindAtDueTime, SettingsKey.remindAllDayTasks,
        SettingsKey.allDayReminderMinute,
    ]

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

/// Preference keys. Synced ones are listed in `SyncedSettingsStore.syncedKeys`; the rest stay on the device.
public enum SettingsKey {
    // Synced
    public static let appearance = "appearance"
    public static let accentColorHex = "accentColorHex"
    public static let dayEndsAtHour = "dayEndsAtHour"
    public static let showCompleted = "showCompleted"
    public static let autoCompleteParent = "autoCompleteParentWhenSubtasksDone"
    public static let resetSubtasksOnRepeat = "resetSubtasksOnRepeat"
    public static let weekStart = "weekStart"
    public static let defaultReminderOffsets = "defaultReminderOffsets"
    public static let defaultDuration = "defaultDuration"
    public static let rolloverEnabled = "rolloverEnabled"
    public static let rolloverDefault = "rolloverDefault"
    public static let remindAtDueTime = "remindAtDueTime"
    public static let remindAllDayTasks = "remindAllDayTasks"
    public static let allDayReminderMinute = "allDayReminderMinute"
    // Device-local
    public static let iCloudSyncEnabled = "iCloudSyncEnabled"
    public static let sidebarArchivedExpanded = "sidebarArchivedExpanded"
    public static let hiddenCalendarIDs = "hiddenCalendarIDs"
    /// `yyyy-MM-dd` of the last logical day this device checked for rollover (§5.6).
    public static let lastRolloverCheckDay = "lastRolloverCheckDay"
    public static let notificationsEnabled = "notificationsEnabled"
}

/// A dictionary-backed store for tests and previews.
public final class InMemoryKeyValueStore: KeyValueStoring {
    public private(set) var values: [String: Any] = [:]
    public init(_ values: [String: Any] = [:]) { self.values = values }
    public func object(forKey key: String) -> Any? { values[key] }
    public func set(_ value: Any?, forKey key: String) { values[key] = value }
}
