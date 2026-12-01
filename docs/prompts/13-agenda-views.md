# 13 — Agenda: List, Day, 3-Day, Week, Month

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.7, D13.

## Goal
A unified agenda of tasks + calendar events with five view modes, where you can complete tasks, dismiss events and reschedule by dragging.

## Do
1. `AgendaViewModel` (pure-ish, testable): given a visible `DateInterval`, merges dated tasks (via queries) and `AgendaEvent`s (minus dismissed, unless "show dismissed" is on, which dims them) into `AgendaItem`s. Layout logic for overlapping timed items (column packing like Calendar.app) lives in `DaylineCore` and is unit-tested.
2. Views (segmented control in toolbar; ⌘1–⌘5 on macOS):
   - **List:** chronological, grouped by day, "Today" pinned; infinite scroll forward, a little backward.
   - **Day / 3-Day / Week:** time grid (hour rows, now-line, auto-scroll to now or 8am), all-day strip on top (all-day tasks + all-day events), timed tasks rendered as blocks sized by `durationMinutes` (default from settings if nil), visually distinct from events (task = checkbox + list color border; event = calendar-color fill).
   - **Month:** grid with up to N compact items per day + "+3 more". Tap a day → Day view.
3. Interactions:
   - Checkbox on task items completes (repeat advances in place with animation).
   - Event context menu / swipe: Dismiss / Undismiss, Open in Calendar.
   - Drag a task block to a new time/day (snap 15 min). Drag the bottom edge to resize the duration. Drag an all-day task into the grid to give it a time. Drag an undated task from a side "Unscheduled" drawer (macOS/iPad) onto the grid.
   - Click empty slot → Quick Add prefilled with that day/time.
4. Navigation: Today button, previous/next, swipe on iOS, date jump (mini month popover).
5. Performance: lazily render only visible days; precompute layout off the main actor; target 60fps scrolling with 200 items/week.

## Acceptance
- Unit tests for the merge + overlap layout (≥ 20 cases).
- Manual: complete, dismiss, drag-reschedule and resize on Mac and iPad. Light/dark screenshots of each mode in the summary.
