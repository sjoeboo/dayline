# Roadmap

M1 (v1.0) is prompts 01–18 in [prompts/](prompts/README.md). What's next is below, in rough priority order: the M2
items from PROJECT.md §7, the follow-ups from [V1_AUDIT.md](V1_AUDIT.md), then M3. Each item is a prompt stub in the
same format as `docs/prompts/`; copy one into `docs/prompts/NN-<slug>.md` and flesh it out before starting.

---

## 19 — Agenda: Unscheduled drawer and cross-week drag

Follow the session protocol in `docs/prompts/README.md`. Read PROJECT.md §5.7.

### Goal
Plan the week by dragging undated tasks onto the agenda, and move tasks across week boundaries.

### Do
1. An "Unscheduled" drawer (Mac: collapsible right panel; iPad: bottom sheet) listing open undated tasks, filterable
   by list. Drag onto a day (all-day) or a time slot (timed, default duration).
2. Edge auto-scroll while dragging in day/3-day/week views, paging to the previous/next range.
3. Extend the pure drag math (`AgendaGeometry`) and its tests for cross-range drops.

### Acceptance
- A task dragged from the drawer to Thursday 10:00 gets that day, time and the default duration; undo restores it.

## 20 — Repeat from completion (`every!`) and repeat end conditions

Read PROJECT.md §5.5, D9. `RecurrenceRule.mode` and `.end` already exist in the JSON but are ignored.

### Do
1. Honour `.fromCompletion`: the next date counts from the completion day. Parser: `every! 3 days`.
2. Honour `.until(day)` and `.count(n)` (track completed occurrences additively in a new schema version).
3. Repeat editor UI for both; summaries ("every 3 days after completion, until Mar 1").
4. TickTick import: map `COUNT`/`UNTIL` instead of noting them.

### Acceptance
- Table tests for every mode/end combination, including month-end clamping; migration test from V1.

## 21 — Completion history and stats

### Do
1. Record completions of repeating tasks (a `Completion` model, additive schema change, CloudKit-safe).
2. A Stats view: completed per day/week, streaks per repeating task, overdue trend. Pure aggregation in the package.

### Acceptance
- Aggregations covered by tests with an injected calendar; the view handles 10k completions smoothly.

## 22 — Mac global quick-add hotkey

### Do
1. A user-configurable global shortcut that opens a floating quick-add panel even when Dayline isn't frontmost.
2. Menu bar extra (optional) showing today's count.

### Acceptance
- Works from any app; the panel adds to the Inbox (or the typed `#list`) and disappears.

## 23 — Search improvements

### Do
1. Search tokens: `#list`, `@tag`, `!priority`, `due:today|overdue|week`, `is:done`.
2. Recent searches; search across completed tasks with a toggle.

### Acceptance
- Parser for search tokens is table-tested and reuses quick-add vocabulary.

## 24 — Multiple windows on Mac and iPad

### Do
1. Per-window navigation state (split `AppState` into app-wide and per-scene parts).
2. "Open in New Window" for lists and the agenda; window restoration of each window's selection.

### Acceptance
- Two windows show different lists; selection and search are independent; both update live.

## 25 — Share extension and Services

### Do
1. iOS/Mac share extension: shared text/URL becomes a task (title + link in notes), with list and date.
2. macOS Services menu item "Add to Dayline".

### Acceptance
- Sharing a Safari page creates a task with the page title and URL.

## 26 — Accessibility Inspector and Instruments pass

The v1 pass fixed what showed up in VoiceOver, AX5 and the 10k-task timings (see V1_AUDIT.md). This one is the full
tool-based audit.

### Do
1. Accessibility Inspector audit on every screen (both platforms); fix findings.
2. Instruments (Time Profiler, SwiftUI, Hangs) with 10k tasks: launch, sidebar, list scrolling, agenda week.

### Acceptance
- No Inspector warnings; no hangs > 250 ms in the recorded flows.

---

## M3: portability (design notes in PROJECT.md §9)

- **27 — Sync abstraction:** a `SyncBackend` protocol and a JSON change log built on the export format.
- **28 — Dropbox/WebDAV backends** with client-side end-to-end encryption (CryptoKit).
- **29 — Self-hosted server and web client** against the same wire format.
- **30 — Google Calendar** direct integration.
