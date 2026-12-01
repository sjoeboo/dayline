# 07 — Clean date/time/duration picker & repeat editor

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.3, §5.5, D13.

## Goal
A clean, simple scheduling UI shared by task detail, context menus and agenda drag results.

## Do
1. `SchedulePicker` view bound to a `ScheduleDraft` value (dueDay, dueMinute, durationMinutes, recurrence, reminderOffsets). Commit and cancel semantics, so nothing writes until Done.
2. Layout:
   - Chips: Today, Tomorrow, This Weekend, Next Week, No Date.
   - Compact month calendar (custom grid: today ring, selected fill, weekend tint, respects week start). Swipe or arrows for months.
   - "Time" toggle → time picker (wheel on iOS, stepper/field on macOS) with quick chips (9:00, 12:00, 17:00, 20:00).
   - Duration chips visible when time is on: 15m, 30m, 1h, 2h, Custom.
   - Repeat row → `RepeatEditor`: presets from `RecurrenceRule` presets + Custom (interval stepper, unit, weekday toggles for weekly, "on day N / on the Nth weekday" for monthly). Live summary via `RecurrenceFormatter`, plus "Next: Tue Dec 8, Thu Dec 10…" preview of the next 3 occurrences.
   - Reminder row → offsets (At time, 5m, 15m, 30m, 1h, 1 day before; multiple allowed).
   - A text field at top: "Type a date…" uses `DaylineParsing` for just the schedule portion (e.g. "every other fri 3pm").
3. Presentation: macOS popover anchored to the date row (and usable from the context menu). iOS sheet with medium/large detents.
4. Replace the stub from prompt 06. Add a "Schedule…" context-menu item that opens it.

## Acceptance
- Every recurrence preset can be created and edited back. Summaries are correct.
- Picker is fully keyboard-operable on macOS (arrow keys move the day, Return confirms, Esc cancels).
- Snapshot of the picker in light and dark mode attached to the session summary.
