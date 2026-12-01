# 15 — Settings

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.12 and D16.

## Goal
A solid, native settings experience that exposes every behavior switch built so far.

## Do
1. Consolidate `DaylineSettings` (`@Observable`): every key, its default, and whether it's **synced** (`NSUbiquitousKeyValueStore`) or **device-local** (`UserDefaults`). Single source of truth; views and services read from it. Unit-test defaults and the synced/local split.
2. macOS: `Settings { }` scene with a tabbed window (General, Tasks, Rollover, Agenda & Calendars, Notifications, Appearance, Sync & Privacy, About). iOS: `Form` pushed from a gear in the root list, same sections.
3. Sections per PROJECT.md §5.12, including:
   - Tasks → "When a repeating task with subtasks repeats": *Reset subtasks* (default) / *Keep subtask state*. Also "Auto-complete task when all subtasks are done" and completed-task visibility.
   - Rollover → enabled, "Day ends at" hour picker with explanatory footer, default action.
   - Appearance → System/Light/Dark, accent palette, compact rows, show list color in rows. Changes apply live.
   - Agenda & Calendars → embeds the calendar selection screen from prompt 12, default duration, week start, show dismissed events.
   - Notifications → permission status, enable, all-day reminder time, default offset.
   - Sync & Privacy → sync status from SyncMonitor, iCloud toggle, ADP explainer, Export/Import (buttons wired in prompt 17; disabled placeholders now), "Reset local data" (destructive, double confirmation).
   - About → version/build, MIT license text, GitHub link, acknowledgements (auto-generated from SPM dependencies' licenses).
4. Each non-obvious setting gets a one-line footer explaining its effect.

## Acceptance
- Change a synced setting on Mac → reflected on iPhone. Device-local ones aren't.
- All settings reachable via keyboard on macOS and announced properly by VoiceOver.
