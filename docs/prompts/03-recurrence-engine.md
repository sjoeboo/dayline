# 03 — Recurrence engine (pure Swift)

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.5 and D9/D10.

## Goal
A deterministic, well-tested recurrence engine in `DaylineRecurrence` with **no** SwiftData import, then wire it into task completion.

## Do
1. `RecurrenceRule: Codable, Hashable, Sendable`:
   - `frequency` (.daily/.weekly/.monthly/.yearly), `interval` (≥1),
   - `weekdays: Set<Weekday>?` (weekly), `monthly: .dayOfMonth(Int) | .ordinalWeekday(ordinal: Int /* 1…4, -1=last */, Weekday)`,
   - `yearly: month + day`,
   - a `version` field for forward-compatible decoding (unknown fields ignored).
   - Leave room for `mode: .fromSchedule | .fromCompletion` and `end: .never | .until | .count`, but only implement `.fromSchedule`/`.never` (M2 scope). Decoding must tolerate the extra cases.
2. `RecurrenceEngine.nextOccurrence(after day: LocalDay, rule:, calendar:) -> LocalDay` and `firstOccurrence(onOrAfter:)`.
   - Month-end clamping (31st → last day), Feb 29 yearly → Feb 28 in non-leap years, "every other week on Mon/Thu" anchored to the original start week, week-start sensitivity.
3. `RecurrenceEngine.advance(task-like value, today: LocalDay)`: if the task is overdue, skip to the first occurrence ≥ today. Otherwise take the next one after the current due day.
4. `RecurrenceFormatter`: human summaries ("Every weekday", "Every 2 weeks on Mon, Thu", "Monthly on the last Friday", "Every year on Dec 12").
5. Presets enum mapping to rules: Daily, Weekdays, Weekly(day of current due), Biweekly, Monthly(by date), Monthly(by Nth weekday), Yearly, Custom.
6. Implement `RecurrenceAdvancing` in `DaylineCore` and wire it into `TaskRepository.complete`: advance `dueDay`, keep time/duration, set `isCompleted = false`, reset subtasks when `resetSubtasksOnRepeat` (passed in from settings; default true).
7. Tests: table-driven, ≥ 60 cases, including DST weeks, leap years, year boundaries, overdue skip-forward, and interval > 1 for each frequency. Add property-style tests: next(after: d) > d always; formatter round-trips presets.

## Acceptance
- Package tests green; engine has no dependency on Foundation `Date()` or SwiftData.
- Completing a repeating task in a repository test moves it forward and un-checks its subtasks.
