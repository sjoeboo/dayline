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
        settings = DaylineSettings(values: store.object(forKey:))
        mirrorToAppGroup()
    }

    /// The widget extension can't read the app's defaults; it reads this copy in the app group (D31).
    private func mirrorToAppGroup() {
        guard let group = SharedStore.groupDefaults else { return }
        for (key, value) in settings.values() { group.set(value, forKey: key) }
    }

    /// Writes only what changed, so an iCloud update for one key doesn't echo every key back.
    private func save() {
        guard !isLoading else { return }
        let old = DaylineSettings(values: store.object(forKey:)).values()
        for (key, value) in settings.values() where !Self.equal(old[key], value) {
            store.set(value, forKey: key)
        }
        mirrorToAppGroup()
        onChange()
    }

    private static func equal(_ lhs: Any?, _ rhs: Any) -> Bool {
        (lhs as? NSObject)?.isEqual(rhs) ?? false
    }

    /// Erases this device's preferences (Reset Local Data). Synced ones come back from iCloud if sync is on.
    func resetDevicePreferences() {
        for key in SettingsRegistry.scopes.keys { store.local.set(nil, forKey: key) }
        load()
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
        // The week-start setting, like the picker preview and the widget/Siri path (SharedStore): weekly rules with an
        // interval of 2+ group weeks by it.
        ScheduleRecurrenceAdvancer(
            calendar: settings.settings.calendar(.autoupdatingCurrent), dayEndsAtHour: settings.settings.dayEndsAtHour,
            resetSubtasksOnRepeat: settings.settings.resetSubtasksOnRepeat
        ).advance(task, completedAt: completedAt)
    }
}
