# 16 — Widgets & App Intents

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.10.

## Goal
Glanceable, interactive widgets and Siri/Shortcuts support.

## Do
1. Widget extension reads the shared SwiftData store (app group; **no CloudKit in the extension**, open it with `cloudKitDatabase: .none` on the same URL). Document the rationale and verify the app still syncs what the widget wrote.
2. Widgets: **Today** (small: count + next 3; medium: next 5 with checkboxes; large: overdue + today) and **Upcoming** (medium/large, next 7 days grouped). Configurable via `AppIntentConfiguration` (choose list/tag filter). Respect accent/list colors and light/dark. Provide accessory (lock screen) small variants on iOS.
3. Interactive: `Button(intent: CompleteTaskIntent(taskID:))` toggles completion via shared repository logic (repeats advance, subtask reset honored).
4. App Intents: `AddTaskIntent(text: String)` runs the NL parser and returns the created task's summary. Also `CompleteTaskIntent`, `OpenListIntent`, `GetTodayTasksIntent` (returns entities). `TaskEntity`/`ListEntity` with `EntityQuery` for Shortcuts pickers. `AppShortcutsProvider` phrases: "Add a task in Dayline", "What's on my Dayline today".
5. Timeline reloads: after app writes, sync merges, and at the logical-day boundary (rollover hour).

## Acceptance
- Add widgets in the simulator, complete a task from the widget, and confirm the app reflects it. Run "Add a task in Dayline" with "call mom tomorrow 5pm" from Shortcuts and confirm the parsed result.
