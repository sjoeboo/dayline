import DaylineModels
import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineCore

/// PROJECT.md §5.12, D16: one source of truth for every preference.
struct SettingsTests {
    @Test func defaults() {
        let s = DaylineSettings()
        #expect(s.defaultListID == nil)
        #expect(s.weekStart == 0)
        #expect(s.launchView == .today)
        #expect(s.defaultPriority == .none)
        #expect(!s.showCompleted)
        #expect(!s.autoCompleteParentWhenSubtasksDone)
        #expect(s.resetSubtasksOnRepeat)
        #expect(s.dayEndsAtHour == 4)
        #expect(s.rolloverEnabled)
        #expect(s.rolloverDefault == .today)
        #expect(s.defaultDuration == 30)
        #expect(!s.showDismissedEvents)
        #expect(s.notifications == NotificationSettings())
        #expect(s.notifications.allDayReminderMinute == 540)
        #expect(s.appearance == .system)
        #expect(s.accentColor.isEmpty)
        #expect(!s.compactRows)
        #expect(s.showListColorInRows)
        #expect(s.showMenuBarIcon)
        #expect(s.menuBarAction == .quickAdd)
    }

    @Test func everyStoredSettingHasAScope() {
        let keys = Set(DaylineSettings().values().keys)
        #expect(keys.isSubset(of: Set(SettingsRegistry.scopes.keys)))
    }

    @Test(arguments: [
        SettingsKey.notificationsEnabled, SettingsKey.launchView, SettingsKey.iCloudSyncEnabled,
        SettingsKey.syncService,
        SettingsKey.serverURL, SettingsKey.serverUsername, SettingsKey.serverUserID, SettingsKey.syncDeviceID,
        SettingsKey.hiddenCalendarIDs, SettingsKey.lastRolloverCheckDay, SettingsKey.sidebarArchivedExpanded,
        SettingsKey.showMenuBarIcon, SettingsKey.menuBarAction,
    ])
    func deviceLocal(_ key: String) {
        #expect(!SyncedSettingsStore.syncedKeys.contains(key))
    }

    @Test(arguments: [
        SettingsKey.appearance, SettingsKey.accentColorHex, SettingsKey.theme, SettingsKey.darkTheme,
        SettingsKey.dayEndsAtHour, SettingsKey.weekStart,
        SettingsKey.defaultDuration, SettingsKey.resetSubtasksOnRepeat, SettingsKey.allDayReminderMinute,
        SettingsKey.defaultListID, SettingsKey.showDismissedEvents,
    ])
    func synced(_ key: String) {
        #expect(SyncedSettingsStore.syncedKeys.contains(key))
    }

    @Test func roundTripsThroughStoredValues() {
        var s = DaylineSettings()
        s.defaultListID = UUID()
        s.weekStart = 2
        s.launchView = .agenda
        s.defaultPriority = .high
        s.showCompleted = true
        s.resetSubtasksOnRepeat = false
        s.dayEndsAtHour = 6
        s.rolloverDefault = .leave
        s.defaultDuration = 45
        s.showDismissedEvents = true
        s.notifications.enabled = false
        s.notifications.defaultOffset = 15
        s.appearance = .dark
        s.theme = .catppuccin
        s.darkTheme = .tokyoNight
        s.accentColor = "green"
        s.compactRows = true
        s.showListColorInRows = false
        s.showMenuBarIcon = false
        s.menuBarAction = .today
        let stored = s.values()
        #expect(DaylineSettings(values: { stored[$0] }) == s)
    }

    @Test func darkThemeFollowsThemeUntilSet() {
        var s = DaylineSettings()
        s.theme = .everforest
        #expect(s.themes == ThemeChoice(.everforest))
        // Stored as "" when it matches, and an empty or unknown value reads back as "same as the theme".
        #expect(s.values()[SettingsKey.darkTheme] as? String == "")
        for stored in ["", "sepia"] {
            let values: [String: Any] = [SettingsKey.theme: "everforest", SettingsKey.darkTheme: stored]
            #expect(DaylineSettings(values: { values[$0] }).darkTheme == nil)
        }
        s.darkTheme = .system
        #expect(s.themes == ThemeChoice(light: .everforest, dark: .system))
    }

    @Test func badValuesKeepDefaults() {
        let stored: [String: Any] = [
            SettingsKey.weekStart: 9, SettingsKey.dayEndsAtHour: 99, SettingsKey.defaultDuration: 1,
            SettingsKey.appearance: "sepia", SettingsKey.defaultListID: "not-a-uuid", SettingsKey.showCompleted: "yes",
        ]
        let s = DaylineSettings(values: { stored[$0] })
        #expect(s.weekStart == 0)
        #expect(s.dayEndsAtHour == 23)
        #expect(s.defaultDuration == 5)
        #expect(s.appearance == .system)
        #expect(s.defaultListID == nil)
        #expect(!s.showCompleted)
    }

    @Test func weekStartOverridesTheCalendar() {
        var base = Calendar(identifier: .gregorian)
        base.firstWeekday = 1
        var s = DaylineSettings()
        #expect(s.calendar(base).firstWeekday == 1)
        s.weekStart = 2
        #expect(s.calendar(base).firstWeekday == 2)
    }

    @Test func placementUsesDefaultListOutsideListsAndDefaultPriority() {
        let list = UUID()
        let today = LocalDayFactory.dec1
        var s = DaylineSettings()
        s.defaultListID = list
        s.defaultPriority = .medium
        #expect(NewTaskPlacement.for(.smart(.today), today: today, settings: s).listID == list)
        #expect(NewTaskPlacement.for(.smart(.inbox), today: today, settings: s).listID == nil, "Inbox stays Inbox")
        let other = UUID()
        #expect(NewTaskPlacement.for(.list(other), today: today, settings: s).listID == other)
        #expect(NewTaskPlacement.for(.agenda, today: today, settings: s).priority == .medium)
    }

    @Test func plannerUsesTheDefaultOffset() {
        var settings = NotificationSettings()
        settings.defaultOffset = 15
        let task = NotificationTaskInput(id: UUID(), title: "t", dueDay: LocalDayFactory.dec1, dueMinute: 900)
        let planned = NotificationPlanner.plan(
            [task], settings: settings, now: instant("2026-12-01T10:00:00-05:00"),
            calendar: calendar("America/New_York"))
        #expect(planned.map(\.offset) == [15])
    }
}

@Suite struct SyncServiceTests {
    @Test func storedChoiceWins() {
        #expect(SyncService.resolve(stored: "server", legacyICloudEnabled: false) == .server)
        #expect(SyncService.resolve(stored: "off", legacyICloudEnabled: true) == .off)
    }

    @Test func withoutAChoiceTheOldICloudSwitchDecides() {
        #expect(SyncService.resolve(stored: nil, legacyICloudEnabled: nil) == .iCloud)
        #expect(SyncService.resolve(stored: nil, legacyICloudEnabled: true) == .iCloud)
        #expect(SyncService.resolve(stored: nil, legacyICloudEnabled: false) == .off)
        #expect(SyncService.resolve(stored: "dropbox", legacyICloudEnabled: false) == .off)
    }
}

enum LocalDayFactory {
    static let dec1 = LocalDay("2026-12-01")!
}
