# 14 — Notifications & reminders

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.9.

## Goal
Reliable local reminders for scheduled tasks, consistent across devices without double-handling.

## Do
1. `NotificationPlanner` (pure, DaylineCore): given tasks, settings, `now`, timezone → the desired set of `PlannedNotification { id: "task-<uuid>-<offset>", fireDate, title, body, taskID }`. Rules: timed tasks fire at due time minus each offset. All-day tasks fire at the "all-day reminder time" (default 09:00) if they have offsets or the global "remind all-day tasks" is on. Only future dates. Take the soonest 60 (iOS 64-cap headroom).
2. `NotificationScheduler`: diff desired vs `pendingNotificationRequests()` and add/remove the minimal set. Triggers: launch, task writes (debounced), remote sync merges, `NSSystemTimeZoneDidChange`, significant time change, setting changes.
3. Category with actions: **Complete**, **Snooze 10 min**, **Snooze 1 hour**, **Tomorrow**. Handle these in the `UNUserNotificationCenterDelegate` via repository writes (works from background on iOS. Use App Intents if that's cleaner). Tapping opens `dayline://task/<uuid>`.
4. Permission: ask the first time a user sets a time/reminder (not on launch). Handle denial gracefully with an inline hint.
5. When a task is completed on another device, the sync merge triggers a reschedule, which removes the now-stale notification.
6. Tests: planner table tests (offsets, all-day, cap, DST, past dates, repeating tasks only plan the current occurrence).

## Acceptance
- Manual: set a task 2 min out on iPhone sim → notification arrives. Complete from the notification → task completes/advances.
