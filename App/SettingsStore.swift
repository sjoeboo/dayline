import DaylineCore
import DaylineModels
import Foundation
import Observation

/// Behaviour settings, persisted in `UserDefaults` for now. Prompt 15 adds the UI and moves synced preferences to
/// `NSUbiquitousKeyValueStore` (D16).
@MainActor
@Observable
final class SettingsStore {
    var settings: DaylineSettings {
        didSet { save() }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var settings = DaylineSettings()
        if let value = defaults.object(forKey: Key.showCompleted) as? Bool { settings.showCompleted = value }
        if let value = defaults.object(forKey: Key.autoCompleteParent) as? Bool {
            settings.autoCompleteParentWhenSubtasksDone = value
        }
        if let value = defaults.object(forKey: Key.resetSubtasksOnRepeat) as? Bool {
            settings.resetSubtasksOnRepeat = value
        }
        if let value = defaults.object(forKey: AppSettingsKey.dayEndsAtHour) as? Int { settings.dayEndsAtHour = value }
        self.settings = settings
    }

    private func save() {
        defaults.set(settings.showCompleted, forKey: Key.showCompleted)
        defaults.set(settings.autoCompleteParentWhenSubtasksDone, forKey: Key.autoCompleteParent)
        defaults.set(settings.resetSubtasksOnRepeat, forKey: Key.resetSubtasksOnRepeat)
        defaults.set(settings.dayEndsAtHour, forKey: AppSettingsKey.dayEndsAtHour)
    }

    private enum Key {
        static let showCompleted = "showCompleted"
        static let autoCompleteParent = "autoCompleteParentWhenSubtasksDone"
        static let resetSubtasksOnRepeat = "resetSubtasksOnRepeat"
    }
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
