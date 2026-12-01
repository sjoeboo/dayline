import DaylineCore
import DaylineModels
import Foundation
import Observation

/// Behaviour settings. Synced ones go through iCloud key-value storage with `UserDefaults` as the local copy
/// (PROJECT.md D16, §5.12); external iCloud changes reload them here. The Settings UI arrives in prompt 15.
@MainActor
@Observable
final class SettingsStore {
    var settings: DaylineSettings {
        didSet { save() }
    }

    @ObservationIgnored let store: SyncedSettingsStore
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var isLoading = false
    /// Called after iCloud changed preferences on another device (the logical day may move).
    @ObservationIgnored var onExternalChange: () -> Void = {}
    /// Called after any settings change (local or from iCloud).
    @ObservationIgnored var onChange: () -> Void = {}

    /// Whether iCloud sync (data and preferences) is on for this device. Device-local; read at launch.
    static var isICloudSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.iCloudSyncEnabled) as? Bool ?? true
    }

    init(defaults: UserDefaults = .standard, useICloud: Bool = SettingsStore.isICloudSyncEnabled) {
        let cloud: KeyValueStoring? =
            useICloud && FileManager.default.ubiquityIdentityToken != nil
            ? UbiquitousKeyValueStore(.default) : nil
        store = SyncedSettingsStore(local: DefaultsStore(defaults), cloud: cloud)
        settings = DaylineSettings()
        if cloud != nil {
            NSUbiquitousKeyValueStore.default.synchronize()
            store.pullFromCloud()
            store.pushMissingToCloud()
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default, queue: .main
            ) { [weak self] note in
                let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
                MainActor.assumeIsolated { self?.cloudChanged(keys: keys) }
            }
        }
        load()
    }

    private func cloudChanged(keys: [String]?) {
        guard !store.pullFromCloud(keys: keys).isEmpty else { return }
        load()
        onExternalChange()
        onChange()
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        var settings = DaylineSettings()
        if let value = store.object(forKey: SettingsKey.showCompleted) as? Bool { settings.showCompleted = value }
        if let value = store.object(forKey: SettingsKey.autoCompleteParent) as? Bool {
            settings.autoCompleteParentWhenSubtasksDone = value
        }
        if let value = store.object(forKey: SettingsKey.resetSubtasksOnRepeat) as? Bool {
            settings.resetSubtasksOnRepeat = value
        }
        if let value = store.object(forKey: SettingsKey.dayEndsAtHour) as? Int { settings.dayEndsAtHour = value }
        if let value = store.object(forKey: SettingsKey.rolloverEnabled) as? Bool { settings.rolloverEnabled = value }
        if let value = store.object(forKey: SettingsKey.defaultDuration) as? Int { settings.defaultDuration = value }
        if let value = store.object(forKey: SettingsKey.remindAtDueTime) as? Bool {
            settings.notifications.remindAtDueTime = value
        }
        if let value = store.object(forKey: SettingsKey.remindAllDayTasks) as? Bool {
            settings.notifications.remindAllDayTasks = value
        }
        if let value = store.object(forKey: SettingsKey.allDayReminderMinute) as? Int {
            settings.notifications.allDayReminderMinute = value
        }
        if let raw = store.object(forKey: SettingsKey.rolloverDefault) as? String,
            let value = RolloverDefault(rawValue: raw)
        {
            settings.rolloverDefault = value
        }
        self.settings = settings
    }

    private func save() {
        guard !isLoading else { return }
        store.set(settings.showCompleted, forKey: SettingsKey.showCompleted)
        store.set(settings.autoCompleteParentWhenSubtasksDone, forKey: SettingsKey.autoCompleteParent)
        store.set(settings.resetSubtasksOnRepeat, forKey: SettingsKey.resetSubtasksOnRepeat)
        store.set(settings.dayEndsAtHour, forKey: SettingsKey.dayEndsAtHour)
        store.set(settings.rolloverEnabled, forKey: SettingsKey.rolloverEnabled)
        store.set(settings.rolloverDefault.rawValue, forKey: SettingsKey.rolloverDefault)
        store.set(settings.defaultDuration, forKey: SettingsKey.defaultDuration)
        store.set(settings.notifications.remindAtDueTime, forKey: SettingsKey.remindAtDueTime)
        store.set(settings.notifications.remindAllDayTasks, forKey: SettingsKey.remindAllDayTasks)
        store.set(settings.notifications.allDayReminderMinute, forKey: SettingsKey.allDayReminderMinute)
        onChange()
    }
}

private final class DefaultsStore: KeyValueStoring {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
    func object(forKey key: String) -> Any? { defaults.object(forKey: key) }
    func set(_ value: Any?, forKey key: String) { defaults.set(value, forKey: key) }
}

private final class UbiquitousKeyValueStore: KeyValueStoring {
    let store: NSUbiquitousKeyValueStore
    init(_ store: NSUbiquitousKeyValueStore) { self.store = store }
    func object(forKey key: String) -> Any? { store.object(forKey: key) }
    func set(_ value: Any?, forKey key: String) { store.set(value, forKey: key) }
}

/// Builds the schedule advancer from the current settings on every completion, so setting changes apply at once.
struct SettingsAwareRecurrenceAdvancer: RecurrenceAdvancing {
    let settings: SettingsStore

    func advance(_ task: TodoTask, completedAt: Date) -> Bool {
        ScheduleRecurrenceAdvancer(
            calendar: .autoupdatingCurrent, dayEndsAtHour: settings.settings.dayEndsAtHour,
            resetSubtasksOnRepeat: settings.settings.resetSubtasksOnRepeat
        ).advance(task, completedAt: completedAt)
    }
}
