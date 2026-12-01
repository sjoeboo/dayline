# 11 — End-of-day rollover prompt

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.6, D11.

## Goal
On the first app open after the day ends, offer to reschedule unfinished tasks, defaulting each to Today.

## Do
1. `RolloverService` (DaylineCore, pure logic + repository writes):
   - `pendingRollover(now:, settings:, lastCheckDay:) -> [TaskRef]`: incomplete tasks with `dueDay < logicalToday`.
   - `apply(_ decisions: [TaskID: RolloverAction])` where `RolloverAction = .today | .tomorrow | .date(LocalDay) | .removeDate | .leave`. Keep `dueMinute`/duration. **Clear subtask completion** on every rescheduled task. Repeating tasks move only the current occurrence.
   - Records `lastRolloverCheckDay` (device-local UserDefaults) after the user acts or taps "Not now".
2. Trigger: on `scenePhase` → `.active` and on the logical-day ticker firing while active. Also handle the case where sync brings in changes. If another device already rescheduled everything, don't prompt.
3. `RolloverSheet` UI: header "Yesterday's unfinished tasks (N)", rows with title/list/original date and a compact menu per row (Today default, Tomorrow, Pick date… (uses SchedulePicker in date-only mode), No date, Leave as is). Footer: "Reschedule" (primary), "Not now". Bulk menu "Set all to…". On macOS a sheet on the main window; on iOS a large-detent sheet.
4. Settings plumbing: enabled (default on), day ends at hour (default 4), default action (Today).
5. Tests: logical day across the 4am boundary, DST night, multi-day gaps (app not opened for a week), repeating overdue task, subtask reset, "Not now" not re-prompting until the next logical day.

## Acceptance
- Simulate by injecting a clock (DEBUG menu: "Advance logical day"). Prompt appears once, applies choices, subtasks unchecked.
