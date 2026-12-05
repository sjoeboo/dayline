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

## M3: self-hosted sync (PROJECT.md D47, §9)

## 27 — Operation log and `SyncBackend`

Follow the session protocol in `docs/prompts/README.md`. Read PROJECT.md §9 and EXPORT_FORMAT.md.

### Do
Done. `DaylineWire` (Foundation-only, in the `DaylinePortable` product for the server) holds the export records,
`SyncOperation`, `HLC` / `HybridClock`, `Replica` (per-field merge) and `WireSnapshot` + `ChangeDetector` (local changes
found by diffing snapshots, PROJECT.md §9). `SyncBackend` is in `DaylineCore`; `CloudKitSyncBackend` (was
`SyncMonitor`) conforms with no change in behaviour.

### Acceptance
- Merging the same ops in any order gives the same state (property test). iCloud sync unchanged.

## 28 — Dayline Server core

Done: `Server/` (Hummingbird 2, system SQLite), `docs/SELF_HOSTING.md`, `compose.yaml`, CI job `server` (tests on
Linux in the image). First run without `DAYLINE_ADMIN_*` logs a one-time admin setup link.

### Do
1. `Server/` Swift package (Linux): Hummingbird, SQLite, depends on `DaylineWire`, `DaylineRecurrence`,
   `DaylineParsing`.
2. Accounts (admin from env on first run, invite links), device tokens, `POST /sync/push`, `GET /sync/pull?cursor=`.
3. Server-rendered admin UI in the Dayline palette: users, invites, tokens, settings.
4. `Dockerfile` (multi-stage, amd64/arm64), `compose.yaml`, `docs/SELF_HOSTING.md`; CI builds and tests on Linux.

### Acceptance
- `docker compose up` gives a working server; two simulated devices converge through it.

## 29 — `ServerBackend` in the apps

Done. `DaylineSync` (package): `ServerClient`, `ServerSyncEngine`, `SnapshotApplier`. App: `ServerSyncBackend`,
`SyncController`, the Sync With picker and server sign-in in Settings → Sync & Privacy. Instead of a socket, it syncs
every 5 minutes while running (plus launch, foreground, 2 s after saves, and iOS background refresh). Verified with the
iPhone simulator and a second device scripted over the API; a real iPhone + Mac run is still to do.

### Do
1. Settings → Sync: iCloud or Dayline Server (URL, sign in with an invite, device token in the Keychain).
2. Persist the device's `HybridClock`, `Replica` and last-synced `WireSnapshot` (Application Support, not the
   store). Sync = export → `ChangeDetector` → push → pull → `Replica` → write the merged snapshot back through an
   applier that updates fields in place (by UUID) and deletes what's gone, in one save. Run on launch, foreground,
   after saves (debounced), a socket while active and background refresh (no APNs; §8).
3. Switching backends uploads the local store; sync status shows server errors.

### Acceptance
- An iPhone and a Mac on one server converge offline-then-online; widgets and notifications follow pulled changes.

## 30 — MCP endpoint

Done. `MCPRoutes` (JSON-RPC over `/mcp`), `MCPTools` (ten tools) and `AssistantTasks` (the rules, server side) in
`DaylineServerCore`; changes are logged in `assistant_changes` and listed with Undo buttons on the Account page.
Search and `NameIcon` moved down to `DaylineParsing` so the server can use them.

### Do
1. Streamable HTTP `/mcp`, off by default; `read` / `write` tokens from the admin UI and the user's account page.
2. Tools mirror the D45 verbs, applying recurrence and quick-add parsing on the server; free text marked untrusted.
3. Each MCP write is recorded and undoable.

### Acceptance
- Claude completes a repeating task through MCP and the apps show the next occurrence.

## 31 — Visual refresh

Two passes done (D48): task cards in every list, the Today ring header, duration-sized blocks in Today, time ranges
on timed rows and in date summaries (detail, quick-add receipt, Siri), and a card radius matched to the system form
sections (24 pt on iOS, 12 pt on Mac) so the detail, schedule picker and settings already sit in the same style.
Principle 1 now covers chrome only. Still to do: an iPhone tab bar (Today, Upcoming, Lists, Search) using the system
`TabView`; checking the Mac look; the sidebar, checklist and iPad screenshots.

### Do
1. Design pass toward a softer, card-based look (floating tab bar, today ring, estimate-sized blocks) in SwiftUI.
2. Record what changes about principle 1 ("system components first") as a decision before building.

### Later
- Dropbox/WebDAV backends with client-side E2E encryption; Google Calendar direct integration.
