# v1 audit

Every requirement in [PROJECT.md](PROJECT.md) §5 and §6, checked against the app on 2026-12-01 (prompt 18).
✅ done · ⚠️ partial · ❌ missing. Every ⚠️ and ❌ is either in M1's "deferred" list below with a reason, or was fixed
during the audit (marked *fixed*). Follow-ups are prompt stubs in [ROADMAP.md](ROADMAP.md).

## 5.1 Navigation
- ✅ Sidebar / root list: smart lists, collapsible folders → lists, tags.
- ✅ Today = logical today + overdue section on top.
- ✅ Upcoming: next 14 days grouped by day.
- ✅ Sort by manual order, due date or priority.
- ✅ Filter by tag in every list — *fixed*: View Options → Filter by Tag (not shown in a tag's own view).

## 5.2 Tasks
- ✅ Row: priority-tinted checkbox, title, metadata (date/time, repeat, list, tags, subtasks `1/3`, notes).
- ✅ Swipe (iOS) and context menus: complete, schedule, priority, move, delete (plus duplicate).
- ✅ Parent/subtask completion rules (auto-complete parent is an opt-in setting).
- ✅ Detail: title, Markdown notes with preview, list, tags (token field, inline create), priority, schedule, repeat,
  reminders, reorderable subtasks (Return adds the next).

## 5.3 Date/time picker
- ✅ "Type a date…" field with live preview; chips; month grid; time and duration; repeat and reminder disclosures.
- ✅ Mac popover with keyboard control; iOS sheet with medium/large detents.

## 5.4 Quick add
- ✅ Every example in the table parses (table-tested in `QuickAddParserTests`).
- ✅ Highlights, tap to remove an interpretation, create unknown list/tag.
- ✅ Entry points: New Task row, ⌘N, "+" on every screen including the iPhone sidebar.

## 5.5 Recurrence
- ✅ Presets and custom rules; next-occurrence on complete, skip-forward when overdue, subtask reset setting.
- ✅ Month-end and Feb 29 clamping; human-readable summaries.
- ⚠️ `mode: fromCompletion` and end conditions are stored but not honoured — M2 by design (D9). Roadmap 20.

## 5.6 Rollover
- ✅ Logical day, prompt on launch/activation/day change/sync import, per-row choices, settings.
- ✅ The welcome cards and the rollover sheet never compete: the check waits for onboarding to close.

## 5.7 Agenda
- ✅ List, Day, 3-Day, Week, Month; last view remembered; ⌘1–5.
- ✅ Tasks and calendar events; all-day row; month drill-in; complete and dismiss in place.
- ✅ Drag to reschedule and resize with 15-minute snapping; calendar selection per device.
- ⚠️ Unscheduled drawer and dragging across week boundaries — deferred (drag works within the visible range). Roadmap 19.
- ✅ VoiceOver: agenda items read as "Task/Calendar event, title, time or all day, …" with Complete/Dismiss actions — *fixed*.

## 5.8 Organization & appearance
- ✅ Editors for folders, lists, tags; palette and custom colours; emoji names; SF Symbol icons.
- ✅ Drag to reorder and to move lists between folders; archive/restore; duplicate list.
- ✅ Theme and accent; palette meets WCAG AA in both modes (`PaletteTests`).
- ✅ Increase Contrast variants of every palette colour reach AAA (7:1) — *added*.

## 5.9 Notifications
- ✅ Timed and all-day reminders; Complete/Snooze/Tomorrow actions; soonest-60 reconciliation; per-device switch.

## 5.10 Widgets & App Intents
- ✅ Today (small/medium/large + Lock Screen) and Upcoming (medium/large), configurable, interactive checkboxes.
- ✅ Add Task, Complete Task, Open List, Get Today's Tasks; App Shortcuts phrases.

## 5.11 Import / export
- ✅ Dayline JSON export (versioned, documented), round-trip tested byte-for-byte.
- ✅ Todoist CSV and TickTick backup import with preview, warnings and Undo Import.

## 5.12 Settings
- ✅ All eight sections, plus Import & Export as its own pane (the spec listed it under Sync & Privacy).
- ✅ Synced vs device-local split in one registry, tested.

## 6. Non-functional
- ✅ Dynamic Type to AX5: task metadata wraps instead of truncating — *fixed* (rows, `FlowLayout`).
- ✅ VoiceOver labels and actions on rows, checkboxes, agenda items, calendar days, onboarding.
- ✅ Reduce Motion respected (row and checkbox animations). Reduce Transparency: no custom materials are used, so
  system bars handle it.
- ✅ Keyboard on Mac: ⌘N, Space, ⌘F, ⌘1–5, ⇧⌘D, plus the new Task menu (⌘↩ complete, ⌃⌘T today, ⌃⇧⌘T tomorrow,
  ⌃⌘0–3 priority, ⌘D duplicate) and Go menu (⌥⌘1–6) — *added*.
- ✅ Performance at 10k tasks / 300 lists (`PerformanceTests`, debug build): Today fetch 37 ms, Upcoming 9 ms,
  counts < 1 ms, all 300 sidebar badges 140 ms (rows are lazy, so far less in practice); parser 0.05 ms per
  keystroke (budget 5 ms). Completed list capped at the 500 most recent — *fixed*. Debug → Seed 10,000 Tasks.
- ⚠️ Instruments traces and an Accessibility Inspector audit weren't recorded (measured with tests and manual
  VoiceOver/AX5 passes instead). Roadmap 26.
- ✅ Localization-ready (String Catalogs; English only).
- ✅ Package line coverage 93.6% (target 85%).

## Prompt 18 extras
- ✅ App icon: light, dark and tinted iOS variants plus the macOS set (placeholder art, `scripts/make-icon.swift`).
- ✅ Onboarding: three skippable cards, once per device.
- ✅ iPad sidebar title no longer truncates to "D" — *fixed* (Debug menu moved to the bottom bar).
- ⚠️ Multiple windows for lists on Mac/iPad — deferred: navigation state is app-wide today. Roadmap 24.
- ❌ Share extension / Services — stretch goal, deferred. Roadmap 25.
- ✅ Window restoration: SwiftUI's default per-window restoration (Mac remembers frames; selection restores from
  the launch view setting).
- ✅ Privacy manifests (app and widget), [PRIVACY.md](PRIVACY.md), version 1.0.0, CHANGELOG, CONTRIBUTING, issue
  templates, ARCHITECTURE, ROADMAP, README screenshots.

## Deferred from M1 (with reasons)

| Item | Why it can wait |
|---|---|
| Unscheduled drawer, cross-week drag | Scheduling works everywhere else (picker, quick add, drag within range); it's a planning nicety. |
| Repeat from completion, end conditions | Spec'd as M2 (D9); the stored format already has room for them. |
| Multiple windows | Needs per-scene navigation state; single-window covers the core flows. |
| Share extension / Services | Stretch goal in the prompt. |
| Instruments / Inspector recordings | Budgets are met in measured tests and manual passes; a tool pass is still worth doing before a wide release. |
