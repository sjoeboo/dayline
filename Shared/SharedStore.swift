import DaylineCore
import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// The store and preferences, as App Intents and widgets reach them (PROJECT.md §5.10, D31).
///
/// The app registers its own container at launch (CloudKit-mirrored), so intents that run in the app process use it.
/// The widget extension opens the same file in the app group *without* CloudKit: only the app mirrors to iCloud, and
/// it exports the widget's writes from the store's persistent history the next time it runs. Two processes mirroring
/// one store would fight over the CloudKit zone.
@MainActor
enum SharedStore {
    static var appGroup: String? { Bundle.main.object(forInfoDictionaryKey: "DaylineAppGroup") as? String }

    private static var registered: ModelContainer?

    /// Called by the app at launch.
    static func register(_ container: ModelContainer) { registered = container }

    static var container: ModelContainer {
        if let registered { return registered }
        let container =
            (try? ModelContainerFactory.make(.localOnly, appGroupIdentifier: appGroup))
            ?? (try! ModelContainerFactory.inMemory())
        registered = container
        return container
    }

    /// Preferences mirrored by the app into the app group, so the widget can read them.
    static var groupDefaults: UserDefaults? { appGroup.flatMap(UserDefaults.init(suiteName:)) }

    static var settings: DaylineSettings { DaylineSettings(values: { groupDefaults?.object(forKey: $0) }) }

    static var calendar: Calendar { settings.calendar(.autoupdatingCurrent) }

    static func tasks() -> TaskRepository {
        let settings = settings
        return TaskRepository(
            context: container.mainContext, now: Date.init,
            recurrence: ScheduleRecurrenceAdvancer(
                calendar: calendar, dayEndsAtHour: settings.dayEndsAtHour,
                resetSubtasksOnRepeat: settings.resetSubtasksOnRepeat),
            settings: { settings })
    }

    static func organization() -> OrganizationRepository {
        OrganizationRepository(context: container.mainContext, now: Date.init)
    }

    static var today: LocalDay {
        LogicalDay.today(now: Date(), calendar: calendar, dayEndsAtHour: settings.dayEndsAtHour)
    }
}
