import DaylineCore
import DaylineModels
import DaylineRecurrence
import Foundation
import Observation
import SwiftData
@preconcurrency import UserNotifications
import os

/// Keeps `UNUserNotificationCenter` in line with `NotificationPlanner` (PROJECT.md §5.9, D29), and handles the
/// notification actions.
///
/// Reconciles on launch, after saves (debounced), after sync imports, on time-zone and significant time changes, on
/// settings changes and when the app becomes active. Permission is requested the first time something needs a
/// reminder, never on launch.
@MainActor
@Observable
final class NotificationScheduler: NSObject {
    enum Permission: Equatable { case unknown, notDetermined, granted, denied }

    private(set) var permission: Permission = .unknown

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pendingReconcile: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Notifications")

    init(services: AppServices, settings: SettingsStore) {
        self.services = services
        self.settings = settings
        super.init()
        center.delegate = self
        center.setNotificationCategories([Self.category])

        // The user's own edits: the first reminder they set is when Dayline asks for permission.
        observers.append(
            NotificationCenter.default.addObserver(
                forName: ModelContext.didSave, object: services.context, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleReconcile(mayAskPermission: true) }
            })
        var names: [Notification.Name] = [
            .daylineRemoteChangesMerged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange,
        ]
        #if canImport(UIKit)
            names.append(UIApplication.significantTimeChangeNotification)
        #endif
        observers += names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleReconcile() }
            }
        }
        scheduleReconcile(after: .zero)
    }

    private static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: NotificationAction.categoryID,
            actions: [
                UNNotificationAction(
                    identifier: NotificationAction.complete.rawValue, title: String(localized: "Complete")),
                UNNotificationAction(
                    identifier: NotificationAction.snooze10.rawValue, title: String(localized: "Snooze 10 Minutes")),
                UNNotificationAction(
                    identifier: NotificationAction.snooze60.rawValue, title: String(localized: "Snooze 1 Hour")),
                UNNotificationAction(
                    identifier: NotificationAction.tomorrow.rawValue, title: String(localized: "Tomorrow")),
            ], intentIdentifiers: [])
    }

    /// Debounced: a burst of saves (typing in the editor) reconciles once.
    /// - Parameter mayAskPermission: Only a user edit may show the permission prompt (never launch, sync or a clock
    ///   change). A pending request keeps the flag if any trigger in the burst had it.
    func scheduleReconcile(after delay: Duration = .milliseconds(600), mayAskPermission: Bool = false) {
        let pastLaunch = Date().timeIntervalSince(launchedAt) > 3
        askOnNextReconcile = askOnNextReconcile || (mayAskPermission && pastLaunch)
        pendingReconcile?.cancel()
        pendingReconcile = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            let ask = self.askOnNextReconcile
            self.askOnNextReconcile = false
            await self.reconcile(mayAskPermission: ask)
        }
    }

    @ObservationIgnored private var askOnNextReconcile = false
    /// Saves in the first seconds after launch (seed data, dedupe, migrations) aren't the user setting a reminder.
    @ObservationIgnored private let launchedAt = Date()

    func reconcile(mayAskPermission: Bool = false) async {
        let current = await center.notificationSettings().authorizationStatus
        permission = Self.permission(current)

        let calendar = Calendar.autoupdatingCurrent
        var notificationSettings = settings.settings.notifications
        notificationSettings.enabled = notificationSettings.enabled && Self.isEnabledOnThisDevice
        let open =
            (try? services.context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { !$0.isCompleted }))) ?? []
        let desired = NotificationPlanner.plan(
            open.compactMap(NotificationTaskInput.init), settings: notificationSettings, now: AppClock.now(),
            calendar: calendar)

        if mayAskPermission, !desired.isEmpty, permission == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            permission = Self.permission(await center.notificationSettings().authorizationStatus)
        }

        let pending = await center.pendingNotificationRequests().map { request in
            PendingNotification(
                id: request.identifier,
                fireDate: (request.content.userInfo["fire"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)),
                title: request.content.title)
        }
        let (add, remove) = NotificationDiff.diff(
            desired: permission == .granted ? desired : [], pending: pending, liveTaskIDs: Set(open.map(\.id)))
        if !remove.isEmpty { center.removePendingNotificationRequests(withIdentifiers: remove) }
        for item in add {
            do { try await center.add(request(for: item, calendar: calendar)) } catch {
                logger.error(
                    "Couldn't schedule \(item.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        if !add.isEmpty || !remove.isEmpty {
            logger.notice("Reminders: +\(add.count) −\(remove.count), \(desired.count) planned")
        }
    }

    private func request(for item: PlannedNotification, calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = body(for: item, calendar: calendar)
        content.sound = .default
        content.categoryIdentifier = NotificationAction.categoryID
        content.threadIdentifier = item.taskID.uuidString
        content.userInfo = [
            "taskID": item.taskID.uuidString, "fire": item.fireDate.timeIntervalSinceReferenceDate,
            "url": DeepLink.task(item.taskID).url.absoluteString,
        ]
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
    }

    /// "Due 3:00 PM · Errands", "In 15 minutes · Errands", "Due today".
    private func body(for item: PlannedNotification, calendar: Calendar) -> String {
        let today = LogicalDay.today(now: item.fireDate, calendar: calendar)
        var when = DueText.day(item.dueDay, today: today, calendar: calendar)
        if let minute = item.dueMinute, let time = TimeOfDay(minutes: minute) {
            let timeText = DueText.time(time, on: item.dueDay, calendar: calendar)
            when = item.dueDay == today ? timeText : "\(when), \(timeText)"
        }
        let lead =
            item.offset == 0 || item.dueMinute == nil
            ? String(localized: "Due \(when)") : String(localized: "In \(ScheduleText.duration(item.offset)) · \(when)")
        return [lead, item.listName].compactMap { $0 }.joined(separator: " · ")
    }

    static var isEnabledOnThisDevice: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.notificationsEnabled) as? Bool ?? true
    }

    private static func permission(_ status: UNAuthorizationStatus) -> Permission {
        switch status {
        case .notDetermined: .notDetermined
        case .authorized, .provisional, .ephemeral: .granted
        default: .denied
        }
    }

    // MARK: - Actions

    fileprivate func handle(action: String, taskID: UUID, snapshot: NotificationSnapshot) async {
        guard let task = services.task(withID: taskID) else { return }
        guard let known = NotificationAction(rawValue: action) else {
            // Tapped the notification itself: open the task (on a Mac, in a new window if all were closed).
            #if os(macOS)
                MainWindow.show(.task(taskID), services: services)
            #else
                services.open(.task(taskID))
            #endif
            return
        }
        var snoozeMinutes: Int?
        services.perform("Notification action") {
            snoozeMinutes = try NotificationActionHandler.apply(
                known, to: task, repository: services.tasks, today: services.appState.today)
        }
        if let minutes = snoozeMinutes {
            let copy = UNMutableNotificationContent()
            copy.title = snapshot.title
            copy.body = String(localized: "Snoozed · \(snapshot.body)")
            copy.sound = .default
            copy.categoryIdentifier = NotificationAction.categoryID
            copy.threadIdentifier = taskID.uuidString
            copy.userInfo = ["taskID": taskID.uuidString]
            let id =
                "\(PlannedNotification.snoozePrefix)\(taskID.uuidString)-\(Int(AppClock.now().timeIntervalSince1970))"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes * 60), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: copy, trigger: trigger))
        }
        scheduleReconcile(after: .zero)
    }
}

extension NotificationScheduler: UNUserNotificationCenterDelegate {
    /// The completion-handler form, finished on the main actor: the async form can resume off the main thread, and
    /// UIKit asserts when its completion updates the app snapshot from there.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let content = response.notification.request.content
        guard let raw = content.userInfo["taskID"] as? String, let taskID = UUID(uuidString: raw) else {
            completionHandler()
            return
        }
        let action = response.actionIdentifier
        let snapshot = NotificationSnapshot(title: content.title, body: content.body)
        Task { @MainActor in
            await self.handle(action: action, taskID: taskID, snapshot: snapshot)
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

/// What a snooze needs from the delivered notification (its content isn't `Sendable`).
struct NotificationSnapshot: Sendable {
    let title: String
    let body: String
}

#if canImport(UIKit)
    import UIKit
#endif
