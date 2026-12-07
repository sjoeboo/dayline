# Dayline — Project Spec

> Open-source (MIT), native task manager for iOS and macOS in the spirit of TickTick / Todoist / Things 3.
> This document is the **source of truth** for every implementation session. Each prompt in
> `docs/prompts/` assumes you have read it. If a session makes a decision that changes this spec,
> update this file in the same change.

---

## 1. Product principles

1. **Native first.** SwiftUI on iOS/macOS 26, system fonts, SF Symbols, standard controls, Liquid Glass
   where the system applies it. Chrome (navigation, toolbars, tab bars, sheets, menus, controls) is always the system's.
   Content may be drawn custom, such as task cards and the Today ring, as long as it lives inside system containers
   and keeps their behaviour: selection, swipes, reordering, keyboard, accessibility (D48). Named color themes may
   recolor content and backgrounds; controls, materials and fonts stay the system's (D50).
2. **Fast capture.** Adding a task must be one text field + Return. Natural language handles the rest.
3. **Calm.** Few colors, generous spacing, no badges/gamification in v1.
4. **Local-first feel.** Every action is instant against the local store; sync is a background concern.
5. **Personal, no collaboration.** Nothing is ever shared between people. A self-hosted server can hold several
   accounts, but each one is a private, isolated dataset (D47). This keeps sync and the data model simple.
6. **Open and portable.** MIT license, JSON export of everything, documented data model.

## 2. Decisions log

| # | Topic | Decision | Notes |
|---|-------|----------|-------|
| D1 | Platforms | iOS 26+, macOS 26+ (iPadOS comes free) | Apple only. No web or Android client planned; the self-host server has only an admin UI (D47) |
| D2 | UI | SwiftUI, multiplatform target | AppKit/UIKit only where SwiftUI can't (e.g., Mac global hotkey, later) |
| D3 | Persistence | SwiftData | Models must obey CloudKit rules (§4.1) |
| D4 | Sync | SwiftData + CloudKit **private** database | `ModelConfiguration(cloudKitDatabase: .automatic)`. A self-hosted server is the alternative backend (D47) |
| D5 | Encryption | No app-level crypto in v1. Rely on iCloud **Advanced Data Protection** | Explain in Settings → Sync & Privacy with a link to Apple's ADP docs |
| D6 | Sharing | Never | No CKShare, no shared DB |
| D7 | Hierarchy | Folder → List → Task → Subtask | One folder level; Inbox is **virtual** (tasks with `list == nil`) |
| D8 | Priority | None, Low, Medium, High (3 levels + none) | |
| D9 | Repeats | Next occurrence computed **from the schedule** (Todoist `every`) | Repeat-from-completion, history, end conditions = later |
| D10 | Repeat + subtasks | On repeat, subtasks reset to incomplete (setting can disable) | |
| D11 | Rollover | "Day" ends at configurable hour (default 04:00). On first foreground after, prompt with overdue tasks, each defaulting to *Today*, per-task override | Rescheduling clears subtask completion |
| D12 | Calendar | EventKit **read-only**. Per-calendar show/hide. "Dismiss" hides an event inside Dayline only | Never writes to user calendars |
| D13 | Duration | Optional duration for timed tasks (default 30 min) → rendered as blocks in day/3-day/week | |
| D14 | Quick add NL | Full syntax: dates, times, recurrence, `#list`, `@tag`, `!1`–`!3` | Inline token highlighting, tap to un-apply |
| D15 | v1 extras | Local notifications, widgets + App Intents, import (Todoist/TickTick) + JSON export | Mac global quick-add hotkey = later |
| D16 | Settings sync | Small user prefs in `NSUbiquitousKeyValueStore`; device-specific prefs in `UserDefaults` | Avoids SwiftData singleton duplication |
| D17 | License | MIT | |
| D18 | Google Calendar | Not v1. Users can add Google accounts to Apple Calendar, which EventKit then sees | |
| D19 | Date value types | `LocalDay`, `TimeOfDay`, `LogicalDay` live in `DaylineRecurrence` | Parser and models need them without importing SwiftData. Floating days are always Gregorian |
| D20 | Stored collections | Arrays are stored as app-encoded JSON `Data` (e.g. `reminderOffsetsData`), never implicit transformables | Stable, documented format for CloudKit and export |
| D21 | Repeat anchoring | A series is anchored on the task's current due day: for "every N weeks" its week is an on-week, with weeks grouped by the device's first weekday. A repeating task with no date starts from today. Overdue completion walks the series forward, so rhythm is kept | `RecurrenceEngine`; Codable rule is versioned, readable JSON (weekday codes `mon`…`sun`) |
| D22 | NL date fallback | No `NSDataDetector` fallback in v1. Own grammar only | It can't take an injected "now" (breaks determinism and table tests) and varies by OS/locale. Benchmarked on 215 chars, release: our full parse 0.08 ms, detector alone 0.15 ms |
| D23 | Quick-add semantics | "today/tomorrow/tonight" use the logical day; "next <weekday>" is strictly after today, bare "<weekday>" may be today; "next week/month" = start of that period; a time alone = its next occurrence on the clock; a repeat with no date starts on the first matching day ≥ today, which anchors the interval; weekday abbreviations and morning/evening need a cue word; bare plural "weekdays"/"weekends" (or "on weekdays/weekends") repeat like "daily", but a bare singular "weekend" stays in the title (with a cue, "on/by the weekend" is this weekend's Saturday; "next weekend" is the one after); a weekday range ("mon-fri", "M-F", "monday through/thru/to friday", wrapping past Sunday) repeats on each day, except "from <day> to <day>" (a move) and "until", which ends a repeat; a part of day straight after a repeat is its time ("every weekday morning"), elsewhere it stays in the title; all-digit `#2` isn't a list | `DaylineParsing`, see `QuickAddParserTests` |
| D25 | Schedule picker semantics | Edits a `ScheduleDraft`; nothing is written until Done. "No Date" clears time, duration, repeat and reminders. A time, repeat or reminder with no day starts today. Preset repeats follow the day; editing a repeat moves the day to its first occurrence on or after it. "This Weekend" = the coming Saturday (today on Sat/Sun). Duration stays nil unless chosen (D13's 30 min is the agenda's default). Typed text uses the quick-add grammar for the schedule only; a time alone keeps the picked day. With several tasks, only the parts the user changed are applied | `ScheduleDraft` in `DaylineCore`, see `ScheduleDraftTests` |
| D26 | Quick-add UI | Attributed `TextEditor` (iOS/macOS 26 rich text), highlighting applied in place after a 40 ms pause (writing attributes mid-keystroke drops input). Un-apply via the summary chips (tapping editable text has to place the caret). `#`/`@` suggestions are an inline strip under the field, not a popover (a popover takes keyboard focus); Tab takes the first. An unknown `#list` is created on add (chip reads "New list ‘X’"); unknown `@tags` too. Context defaults (list, tag, Today) show as dashed chips and can be removed; parsed values win. Return adds and keeps the field; ⌘/⇧Return adds and opens the task. Undo is registered with the window's `UndoManager` and offered in a 5 s receipt. The ⌘N / "+" sheet adds List, Date, Priority and Tags menus (`QuickAddPicks`) that show what the task will get; precedence is typed > picked > context. Picking a list, priority or date removes the typed token it replaces (a picked day keeps a typed time; "No Date" removes date, time, duration and repeat), and in the sheet the menus replace the dashed context chips | `QuickAddCatalog`/`QuickAddDraft`/`QuickAddPlan` in `DaylineCore`, `QuickAddTests`, `DaylineUITests` |
| D27 | Colors & names | `colorHex` stores a palette key (`"green"`) or a custom `#RRGGBB`; old palette hex values read as their key. `DaylinePalette` has 13 colors, each with light/dark variants at WCAG AA (4.5:1) on row backgrounds (`PaletteTests`). Names are stored `NameNormalization.clean` (trim, single spaces, NFC) and matched by `key` (also case/diacritic/width-folded, variation selectors dropped; emoji kept). A list named "🏠 Home" matches `#Home`, `#home`, `#🏠 Home` and `#"🏠 Home"`: the parser receives known list names so a `#` can span several words. A list with a symbol icon shows its full name; without one, a leading emoji is the icon | No schema change: one field, two forms |
| D28 | Sync hardening | CloudKit container passed explicitly; unsigned builds (`DAYLINE_CLOUDKIT_ENABLED = NO`) never touch CloudKit. `SyncMonitor` (now `CloudKitSyncBackend`, D47) shows status from mirroring events + account status. `DedupeService` merges same-named folders/tags, same-named lists in the same folder, and duplicate dismissed events on launch and after each import; survivor = oldest `createdAt`, ties (and tags) by smallest UUID, so every device agrees. Synced prefs: `SyncedSettingsStore` (iCloud KVS + `UserDefaults` copy). Device sync choice ("Sync With", D47) applies on relaunch | docs/SYNC.md |
| D29 | Reminders | Planner/diff/scheduler split; soonest 60 requests; snoozes are one-off requests outside the plan; permission asked on the first reminder-producing edit | §5.9 |
| D30 | Settings | `DaylineSettings` holds every preference; `SettingsRegistry` decides synced vs device; `SettingsStore` writes only changed keys. Default list applies where the view implies none (not Inbox). Reset Local Data is disabled while iCloud Sync is on (it would delete everywhere). Acknowledgements come from `scripts/acknowledgements.sh` (none today) | §5.12 |
| D31 | Widgets | The widget opens the same SwiftData store in the app group, local-only (CloudKit stays in the app). Settings reach it through a copy of `DaylineSettings.values()` the app mirrors into the app-group defaults. Timelines refresh at the next logical-day boundary and on app saves (debounced 1 s). Widget/intent code shared by both targets lives in `Shared/` | §5.10 |
| D32 | Import/export | Dayline JSON v1 (`docs/EXPORT_FORMAT.md`) is the full export and the future sync wire format: additive-only within a version, ms-rounded UTC timestamps so a round trip is byte-identical, synced settings only. Every import goes file → pure `ImportPlan` (export-shaped records + warnings) → preview → one-save `ImportApplier.apply`, whose `Result` lists exactly what was created for Undo Import. Dayline JSON merges by UUID (keep mine / replace); other apps land in an "Imported from …" folder; tags merge by normalized name. Todoist CSV priority is the p-number (1 = High) | §5.11 |
| D33 | Polish | Task lists filter by one tag (View Options; cleared on navigation). Completed shows the 500 most recent. Palette colours get Increase Contrast variants computed to AAA (`DaylineColor.highContrast`). Onboarding is three cards, once per device (`hasSeenOnboarding`, device-local), skipped for in-memory runs, and the rollover check waits for it. v1 audit: `docs/V1_AUDIT.md`; follow-ups: `docs/ROADMAP.md` | §5.1, §6 |
| D34 | Agenda | A sixth view, **Timeline** (⌘6): one day as a vertical line, nodes sized by duration, labelled free time (tap to add a task there), a now marker, all-day events on top and untimed tasks under Anytime. Ordering is `DayTimeline` (pure, tested). On iPhone the view switcher is the title menu and ‹ Today › sits in the bottom bar; wider layouts keep the segmented control | §5.7 |
| D35 | Recurrence | Repeat modes and ends are live (no schema change: they live in the rule JSON). `every!` repeats one interval after the completion day; `until <date>` ends once the next occurrence passes it; `(for) N times` stores occurrences left and counts down. `RecurrenceEngine.step` returns the next day or `.ended` (the task just completes). Preset matching ignores mode/end, and changing day or preset keeps them | §5.5 |
| D36 | History | `SchemaV2` adds `Completion` (task id as a value, title/list copied, completedAt, wasRepeating): one per completion, each occurrence of a repeat included; reopening removes the latest. Additive, lightweight-migrated (tested on an on-disk V1 store). `CompletionStats` (pure) gives the last 14 logical days, today/this week/total, current and best streaks and the most-done repeating tasks; shown at the top of Completed. Exported as `completions` (optional within v1) | §4.2, §5.2 |
| D37 | Search | The search field takes tokens (`SearchQuery`): all words must match title or notes; `#list`/`@tag` by normalized prefix; `!1-3`/`p1-3`; `due:today|tomorrow|overdue|week|none`; `is:done|open|repeating` (`is:done` fetches completed tasks too). Unknown `x:y` stays a word | §5.1 |
| D38 | Mac | Global Quick Add: a Carbon hotkey (sandbox-safe, no accessibility permission) from a fixed list (default ⌃⌥Space, or off; device-local) toggles a non-activating floating panel with the Quick Add field. Return adds and closes, ⌘Return adds and opens the task, Esc closes | §5.4 |
| D39 | Capture | A share extension (iOS + macOS, `Share/`) turns shared pages, links and text into a task through the quick-add parser, keeping the link in the notes; it writes the app-group store like the widget. macOS Services → "Add to Dayline" does the same for selected text. Search now covers all tasks, flat, whatever list is showing | §5.4 |
| D40 | Windows | A list can open in its own window (Mac, iPad): `WindowGroup(id: "list", for: UUID)` hosting `ListWindow`, which owns its own `AppState` and `AppServices` (sharing the context and settings), so selection, search and sort are per window and menu commands follow the focused one. Restores to the same list | §5.8 |
| D41 | Action button | A "New Task" control (`ControlWidgetButton` running `NewTaskIntent`, iOS 18+/macOS 26) lets the Action button, Control Center and the Lock Screen open Quick Add directly. The intent opens the app and returns `OpenURLIntent(dayline://new)`, so one deep-link path presents the sheet however it was triggered. Voice entry stays the "Add Task" App Shortcut | §5.10 |
| D42 | List types | A list is **Tasks** (default) or **Checklist** (groceries, gift ideas: things to check off, not schedule). One `kind` attribute on `TaskList` in `SchemaV3` (lightweight V2→V3; V3 copies every model that reaches `TaskList`). Checklist items stay out of the agenda's Unscheduled tray, the Completed list and completion history (D36); checked items always show in a "Checked" section with Uncheck All (reuse the list) and Clear (delete, confirmed). Items can still take a date if typed, and then appear in Today/Upcoming like any task. Chosen over a per-list "hide from tray" flag because the kind also drives history, the checked section and the default icon. Exported as `kind` (absent = tasks) | §4.2, §5.7 |
| D43 | Sort per view | Each view (smart list, list, tag) keeps its own sort, synced as one string setting `viewSorts` (`view=sort;…`; only choices that differ from the default are stored, so picking the default again forgets it). Defaults: Due Date for Today/Upcoming/All, Manual for Inbox/lists/tags (where drag-to-reorder lives). Replaces the single session-only `AppState.sort` | §5.12 |
| D44 | Completion undo | Completing returns a `CompletionUndo` per task (`TaskRepository.completeUndoably`): the previous `dueDay`, `recurrence` and checked subtask IDs. `undoCompletion` restores them and deletes the latest `Completion`. Needed because `uncomplete` can't reverse a repeating task's advance. Surfaced as a transient toast (`AppState.completionToast`), not the window `UndoManager`, so it works on iPhone without shake-to-undo | §5.2 |
| D45 | Assistants (Siri, Shortcuts, Apple Intelligence) | The App Intents layer is how assistants drive Dayline, so it covers the everyday verbs: add, complete, reschedule (day only, keeps the time), move to list (empty = Inbox), set priority, add/remove tag (idempotent `TaskRepository.setTag`, not a toggle), search (the D37 search syntax), get today/overdue/list tasks, open task/list. `TaskEntity` exposes `@Property`s (due date, list, tags, priority, notes…) so Shortcuts and its "Use Model" action can reason over tasks. `TaskEntity` and `ListEntity` are `IndexedEntity`: the app keeps open tasks and unarchived lists in Spotlight (`SpotlightIndexer`), sending only what changed since the last pass (`SpotlightIndex` signatures + `IndexDiff`, state in Caches), and re-indexing tasks at rollover for the relative due text. Tapping a result runs `OpenTaskIntent` / `OpenListEntityIntent`. Ten App Shortcuts (the system maximum) | §5.10 |
| D46 | "+" placement | Inside a list, every "+" adds to that list. The task list's "+" builds its placement from its own `selection` (not `AppState.selection`); the iPhone sidebar's "+" (its bottom bar can stay up over a pushed list) adds to the selected list or tag, else the Inbox. Default priority applies to both | `NewTaskPlacement.for(_:today:settings:)`, `.sidebarButton(_:settings:)`, `AppShellLogicTests` |
| D50 | Named themes | A synced **Theme** (`DaylineTheme`: System, Catppuccin, Dracula, Everforest, Tokyo Night, Ayu) sits beside the System/Light/Dark **Appearance**, which picks the theme's light or dark variant (Latte/Mocha, Alucard/Dracula, Everforest Light/Dark, Tokyo Night Day/Night, Ayu Light/Dark). An optional synced **Dark Theme** (`darkTheme`, "" = same as Theme) lets dark appearances use a different theme, so light and dark pair any two (Catppuccin Latte by day, Tokyo Night by night, or System on one side); `ThemeChoice` holds the pair and `ThemeState` stores it. Since one side can be System, the themed view helpers decide per color scheme (`ThemeModifier`), not once per theme. A `ThemeVariant` sets canvas, card, accent, the selected-card fill and the 13 palette entries; palette keys stay the stored list/tag colors, so a theme recolors existing lists without touching data, while custom `#RRGGBB` colors stay as picked. Status colors (overdue, priority, success) go through `ThemeRole`. Every derived color is pushed to AA against that variant's canvas and card (AAA with Increase Contrast), and the selection fill to AA under white text, checked by `ThemeTests`; so a pale theme accent such as Ayu Light's amber darkens. "System Accent" means the theme's accent. Colors are dynamic platform colors reading `ThemeState` at draw time (the widget sets it from the app-group settings copy); a theme change rebuilds the window's views (`.id`), and on iOS Settings is presented above that, so it stays open. System theme output is unchanged. Light appearances fill tints 1.5× as strongly (`TintFill`), since the same opacity reads pastel on white (#16). Text color, fonts (#18), system forms (settings, schedule picker) and the Mac sidebar's row chrome stay system. Every screen takes the theme: forms are `ThemedForm` (canvas + card rows), lists use `themedBackground`/`themedRowBackground` (or `themedClearRowBackground` for rows straight on the canvas), plain screens and sheets `themedCanvas`, edge bars `themedBar`; status colors are `.danger`/`.warning`/`.success`. The share extension loads the theme from the app-group settings like the widgets. `ThemeConsistencyTests` scans the sources for bare `Form`, hard-coded status hues and system grouped backgrounds | §1, §5.8, §5.12 |
| D51 | Mac menu bar icon | On by default; Settings → General → *Show in Menu Bar* (device-local, `showMenuBarIcon`) and *Clicking the Icon Shows* (`menuBarAction`): **Quick Add**, a `MenuBarExtra` window with the Quick Add field (Return adds and closes, ⌘Return opens the task), or **Today's Tasks**, a menu of today's and overdue open tasks (12, then "N More in Today…") with New Task (the global panel), Open Dayline, Settings and Quit. Two `MenuBarExtra` scenes, one per style, each inserted only when chosen. The `isInserted` bindings ignore writes: SwiftUI writes `false` into them on scene updates, and acting on that hid the icon or looped the app body until the stack overflowed. The Today menu takes plain snapshots from `MenuBarToday` (refetched after saves, merged remote changes and a new logical day), not an `@Query`, so nothing refetches inside the scene update. The app keeps running with no windows; `MainWindow.show` reopens the main window (`WindowGroup(id: "main")`). Split-view column widths (issue #15) are saved only while the mouse is down, so the split view's own layout passes when it is rebuilt (agenda ↔ lists) no longer drift the sidebar; one sidebar width for every view, default 260 pt | §5.4, §5.12 |
| D47 | Self-hosted sync | Users pick a sync backend: **iCloud** (CloudKit, as today) or a **Dayline Server** they run. The server is Swift (Hummingbird) on Linux, shipped as one container image with SQLite on a volume. It reuses the Foundation-only `DaylineRecurrence` and `DaylineParsing`, so its rules match the apps'. Accounts are isolated (no sharing; principle 5); sign-up is by admin invite. Clients stay SwiftUI, Apple only, and keep SwiftData as the local store; at sync time a device compares the store with what it last synced and sends the differences as per-field operations (hybrid logical clock + device id, stamped with the edit time), and the server keeps an append-only op log per account with per-field last-writer-wins. The server also serves an MCP endpoint (scoped tokens, writes undoable) and a small server-rendered admin UI. Calendars stay on-device (EventKit); the server never sees them | §9 |
| D49 | Timeline widget | An iOS widget (small, medium, large, extra large, Lock Screen rectangular, inline and circular) shows the rest of today's Agenda timeline: tasks and calendar events in order, free time between them and the now marker, built from the same `AgendaMerge` → `DayTimeline` as the app and fitted by `TimelineWidgetContent` (events that are over drop off, but a task stays until it's checked off: a late one keeps its place ahead of the now marker with its time in red; "+N later" when the rest doesn't fit). Overdue tasks join Anytime ("Still to do"), and the day reads as free only when no task is open. On the Lock Screen late and untimed tasks never push the next item off: it shows next first, then what's left to check off. The Today widget's Lock Screen circle is the Today ring (done against still due) when no list or tag filter is set. The extension reads EventKit itself, read-only and only when the app already has full access (it never asks); the app mirrors its hidden-calendar choice into the app-group defaults. Entries every 15 minutes and at each item's start and end, until the logical day ends. Tasks check off in place (`CompleteTaskIntent`); a tap opens `dayline://timeline`. Not on the Mac yet | §5.10 |
| D48 | Visual refresh | Principle 1 narrowed to chrome: content can be custom. Task rows become rounded cards on the grouped canvas, drawn as `List` row backgrounds and insets (`TaskCardStyle`, `.taskCard()`), so the system list still does selection (a selected card fills with the accent), swipes, reorder, context menus and keyboard. Today opens with a header card: a ring of done-today against still-due (today and overdue), the date and the planned time (`TodayProgress`); with nothing left and something done, the empty state shows the full ring. In Today a timed task's card grows with its duration (`TaskCardMetrics`: +6 pt per quarter hour past 15 minutes, capped at 3 h) and reads as a calendar block: start time on the metadata line, end time at the card's foot, a track from the checkbox down to it, so the height isn't blank space; elsewhere timed rows show their range ("10:00 – 11:30 AM"), as do date summaries (detail, quick-add receipt, intents). Cards use the system form sections' radius (24 pt on iOS, 12 pt on Mac), so detail, the schedule picker and settings, which stay system forms, match. Increase Contrast outlines cards. The Mac sidebar and iPhone navigation (still the split view's stack, no tab bar) keep their look for now | §1, §5.2 |
| D24 | Notes Markdown | Own block reader (`MarkdownReader`: headings, lists, `[ ]` items, code, quotes, rules) + `AttributedString(markdown:)` for inline styles and links. No package | `swift-markdown-ui` is in maintenance mode; Apple `swift-markdown` brings cmark-gfm and still needs a renderer. Notes are short; a tested 150-line reader is the smaller risk |

## 3. Architecture

```
Dayline.xcodeproj  (generated by XcodeGen from project.yml)
├── App/                    # multiplatform SwiftUI app target (iOS + macOS)
│   ├── DaylineApp.swift
│   ├── Features/           # Sidebar, TaskList, TaskDetail, QuickAdd, Agenda, Settings, Rollover
│   └── Platform/           # #if os(macOS) / os(iOS) specifics
├── Widgets/                # WidgetKit extension (+ App Intents)
└── Packages/DaylineKit/    # local Swift package — all logic that can be unit-tested headless
    ├── Sources/DaylineModels/      # SwiftData @Model types, schema versions, migrations
    ├── Sources/DaylineCore/        # repositories, services (rollover, notifications scheduling logic)
    ├── Sources/DaylineRecurrence/  # pure-Swift recurrence engine + LocalDay/TimeOfDay/LogicalDay (no SwiftData)
    ├── Sources/DaylineParsing/     # natural-language quick-add parser (no SwiftData import)
    ├── Sources/DaylineImport/      # Todoist/TickTick importers, JSON export/import
    └── Tests/...
```

Rules:
- **Pure logic lives in the package** and is covered by `swift test`. Views stay thin.
- `DaylineRecurrence` and `DaylineParsing` take an injected `Calendar`, `TimeZone`, and `now: Date`. Never call `Date()` inside them.
- Use Swift Testing (`import Testing`) for new tests. Swift 6 language mode with strict concurrency.
- Views use `@Query` for reads; writes go through small repository/service types on the main actor so business rules
  (repeat on complete, subtask reset, rollover) are in one place.
- App group container shared with the widget extension; the widget reads the same SwiftData store.

## 4. Data model

### 4.1 CloudKit compatibility rules (non-negotiable)
- No `@Attribute(.unique)`. CloudKit can't enforce uniqueness across devices.
- Every stored property is optional **or** has a default value.
- Every relationship is optional and has an explicit inverse. No `.deny` delete rules.
- Only additive (lightweight) schema changes after the first CloudKit deploy. Use `VersionedSchema` from day one.
- Never create "singleton" rows on launch (e.g., an Inbox list or Settings row). Two devices would each create one → duplicates. This is why Inbox is virtual (D7) and prefs live outside SwiftData (D16).
- Ordering uses `sortOrder: Double` (fractional indexing: insert between a and b as `(a+b)/2`; renormalize rarely).

### 4.2 Entities

```
Folder      id: UUID, name: String (emoji allowed), colorHex: String?, sortOrder: Double,
            isCollapsed: Bool, createdAt, updatedAt, lists: [TaskList]?

TaskList    id, name (emoji allowed), colorHex?, symbolName: String?, sortOrder,
            folder: Folder?, tasks: [TodoTask]?, isArchived: Bool, createdAt, updatedAt,
            kind: String = "tasks"   // "checklist" (V3, D42)

Tag         id, name (emoji allowed, stored without '@'), colorHex?, sortOrder, tasks: [TodoTask]?

TodoTask    id, title: String, notesMarkdown: String,
            priority: Int (0 none, 1 low, 2 med, 3 high),
            // Floating local date/time — survives travel and DST.
            dueDay: String?        // "yyyy-MM-dd" (nil = no date)
            dueMinute: Int?        // minutes after midnight (nil = all-day)
            durationMinutes: Int?  // only meaningful with dueMinute
            reminderOffsets: [Int] // minutes before due; [] = none. Stored as JSON Data in `reminderOffsetsData` (D20)
            recurrence: Data?      // Codable RecurrenceRule (see DaylineRecurrence)
            isCompleted: Bool, completedAt: Date?,
            list: TaskList?        // nil = Inbox
            tags: [Tag]?, subtasks: [Subtask]?,
            sortOrder, createdAt, updatedAt

Subtask     id, title, isCompleted: Bool, sortOrder, task: TodoTask?

DismissedEvent   // agenda "dismiss" for calendar events (D12)
            id, eventExternalID: String   // EKEvent.calendarItemExternalIdentifier (stable across devices)
            occurrenceDay: String         // "yyyy-MM-dd" — distinguishes recurring event instances
            dismissedAt: Date
```

Notes:
- `dueDay` / `dueMinute` are **floating** (no timezone). "Today" and "overdue" are computed from the device's current
  calendar plus the rollover hour. Convert to a `Date` only at the edges (notifications, agenda layout).
- `id: UUID` is our own identity for import/export and deep links. Don't rely on `PersistentIdentifier` outside a single device.
- Deleting a List cascades to its tasks. Deleting a Folder moves its lists to "no folder" (nullify), after confirmation.
- Completed repeating tasks are **not** kept as separate rows in v1. Completion advances the same task (D9).

## 5. Features (v1)

### 5.1 Navigation
- **Sidebar (macOS) / root list (iOS):** Smart lists (Inbox, Today, Upcoming, All, Completed), then Folders (collapsible) → Lists, then Tags. On iPhone (compact width) the smart lists and Agenda are a two-column grid of coloured tiles with counts for Inbox, Today and Upcoming (Today also shows how many are late; All isn't counted, since that loads every task). A collapsed folder shows the total of its lists' counts.
- **Today:** tasks due on the logical today plus overdue (overdue section on top).
- **Upcoming:** next 14 days grouped by day.
- Every task list supports sorting by manual order, due date or priority, and filtering by tag (View Options, D33).

### 5.2 Tasks
- Row: checkbox (priority-tinted ring), title, compact metadata line (date/time, repeat glyph, list, tags, subtask count `2/5`), trailing priority glyph (`!`–`!!!`, so priority never relies on colour). Under a header that names the due day (Today's "Today" section, an Upcoming day) the row shows only the time, in secondary colour. The list's colour is the leading bar only (no dot beside the name).
- Completing shows a toast with Undo for 4 s (and a success haptic), in task lists and the Agenda; the completion is also registered with the window undo manager, so ⌘Z / shake undoes it. Undo restores the task exactly, including a repeating task's previous occurrence and checked subtasks, and takes back its completion record (D44).
- Swipe (iOS) / context menu (both): complete, schedule (Today/Tomorrow/Next week/Pick…), priority, move, delete. On iOS the leading swipe completes; the trailing swipe is Tomorrow (the full-swipe action), Schedule…, Delete, so a long swipe defers rather than deletes.
- Fewer taps: tapping a row's date opens the schedule picker for that task; the Overdue section header has a Reschedule menu (Today/Tomorrow/Next Week/Pick a Date…) for all overdue tasks at once.
- Completing a parent task does **not** auto-complete subtasks unless all done; completing all subtasks does not auto-complete the parent.
- Detail (no repeated title in the iPhone navigation bar; tags are one row of chips with the add field): title, then Date with one-tap chips (Today/Tomorrow/Next Week/None; the matching one is filled), Markdown notes (shown formatted; tap or the pencil to edit, leaving the field shows them formatted again), priority as four buttons (the chosen one filled in its colour), list picker, tags (token field, create inline), priority, date/time/duration, repeat, reminders, subtasks (reorderable, Return adds next).

### 5.3 Date/time picker (clean & simple)
- "Type a date…" field at the top (quick-add grammar, schedule part only, live preview; Return applies).
- Chips: Today, Tomorrow, This Weekend, Next Week, No Date (clears the schedule). Menus offer Today/Tomorrow/Next Week/No Date + "Schedule…".
- Compact month grid (today ring, selected fill, weekend tint, device week start; arrows/swipe page months); optional time toggle → time wheel (iOS) / stepper field (macOS) with 9:00/12:00/17:00/20:00 chips; duration chips (15m/30m/1h/2h/custom).
- Repeat row (presets labelled with their summary, or Custom: interval, unit, weekdays, monthly by day or Nth weekday; live summary + next 3 dates) and Reminder row (at time, 5m, 15m, 30m, 1h, 1 day before; several allowed) as disclosures.
- On macOS a popover (date row, or the first selected list row for "Schedule…" / ⇧⌘D); arrows move the day, Page Up/Down a month, Return confirms, Esc cancels. On iOS a sheet with `.presentationDetents([.medium, .large])`. Semantics: D25.

### 5.4 Natural-language quick add (D14)
Examples that must parse:

| Input | Result |
|---|---|
| `make coffee 6am tomorrow` | title "make coffee", tomorrow 06:00 |
| `pay rent every month on the 1st #Home !3` | monthly day 1, list Home, high |
| `standup every weekday 9:30 for 15m @work` | Mon–Fri 09:30, 15 min, tag work |
| `gym every mon, wed, fri 7pm` | weekly on M/W/F 19:00 |
| `long run weekends 8am` | Sat + Sun 08:00 ("weekdays", "on weekends", "every weekend" too) |
| `water plants every other week` | biweekly from today |
| `call mom next sunday` | upcoming Sunday, all-day |
| `renew passport in 3 weeks` | today + 21 days |
| `birthday dec 12 every year @🎉` | yearly Dec 12, tag 🎉 |
| `review 🍕 menu` | title unchanged (emoji isn't a token) |

- Tokens: `#name` (list; quoted `#"Side Projects"` for spaces), `@name` (tag, emoji-safe), `!1`/`!2`/`!3` (low/med/high; also `p1`–`p3` aliases where p1 = high, Todoist-style), date/time/recurrence phrases.
- Parser returns `ParsedTask { title, dueDay?, dueMinute?, durationMinutes?, recurrence?, listName?, tagNames[], priority?, tokens: [Range + kind] }`.
- Quick-add UI highlights recognized ranges; tapping a highlight removes that interpretation (text stays in title).
- Unknown `#list` → offer "Create list ‘X’" (and create it on add); unknown `@tag` → created automatically.
- Entry points: the "New Task" row at the end of every list (Return adds and stays for the next), ⌘N (macOS sheet)
  and "+" (iOS compact sheet; adds one task: Add/Return saves and closes, Cancel discards, no swipe-away while there's
  text), which is
  also on the iOS sidebar so adding is always one tap away (from there it adds to the selected list or tag, else the
  Inbox; D46). The UI is D26.
- Parser is deterministic and table-tested. Start from our own grammar for recurrence/tokens; use `NSDataDetector` (or a vetted chrono port) only as a fallback for free-form dates.

### 5.5 Recurrence (D9, D10)
`RecurrenceRule` (Codable): `frequency` (daily/weekly/monthly/yearly), `interval` (≥1), `weekdays: Set<Weekday>?`,
`monthDay: Int?` or `ordinalWeekday (e.g. 2nd Tue, last Fri)?`, `weekdaysOnly` shorthand.
- Covered presets: Daily, Weekdays, Weekly (choose days), Every 2 weeks, Monthly (by date or Nth weekday), Yearly, Custom "every N <unit>".
- Repeat from Schedule or Completion (`every!`), ending Never, On a date (`until …`) or After N times (`N times`) (D35).
- **On complete:** compute next `dueDay` strictly after the current `dueDay` by schedule (if the task was overdue, skip forward to the first occurrence ≥ logical today). Keep `dueMinute`/duration. Set `isCompleted = false`. If setting `resetSubtasksOnRepeat` (default true), uncheck all subtasks.
- Month-end edge cases: "monthly on the 31st" → last day of shorter months. Feb 29 yearly → Feb 28 in non-leap years.
- Human-readable summary: "Every 2 weeks on Mon, Thu".

### 5.6 Rollover prompt (D11)
- Logical day = calendar day shifted by `dayEndsAtHour` (default 4). A task is **overdue** if `dueDay < logicalToday` and not completed.
- On scene becoming active, if `lastRolloverCheckDay < logicalToday` **and** overdue tasks exist, present a sheet listing them, each with a segmented choice defaulting to **Today** (Today / Tomorrow / Pick date / Remove date / Leave). Buttons: *Reschedule*, *Not now*.
- Rescheduling sets the new `dueDay`, keeps time, and **clears subtask completion**.
- Repeating overdue tasks: default "Today" moves the *current* occurrence; it doesn't skip the series.
- `lastRolloverCheckDay` is per-device (UserDefaults), so each device can prompt. Once tasks are rescheduled on one device, the others see nothing overdue and won't prompt.
- Settings: enable/disable, day-end hour, default action (Today / Tomorrow / Leave), all synced.
- Implementation: `RolloverService` (DaylineCore) + `RolloverSheet`. Checked on launch, on becoming active, when the
  logical day ticks over while open, and after sync imports; an open sheet drops tasks another device rescheduled and
  closes when none are left. "No Date" clears the whole schedule (D25); "Leave as is" is the only choice that keeps
  subtask checks. Debug builds: Debug → Advance Logical Day (⌥⌘D) shifts the app clock (`AppClock`) a day.

### 5.7 Agenda (D12, D13)
- Views: **List** (chronological, grouped by day), **Day**, **3-Day**, **Week**, **Month**, **Timeline** (one day as a vertical line with free time; D34). Persist last-used view.
- Content: tasks with due dates (+ timed tasks with durations as blocks) and EventKit events from enabled calendars.
- All-day row at the top of day/3-day/week. Month cells show dots/compact titles; tap a day to drill in.
- Complete a task in place (checkbox on the block/row). Dismiss an event in place (dims it, then hides it if "hide dismissed" is on) → `DismissedEvent`.
- Drag a timed task to reschedule; drag the bottom edge to change duration (day/3-day/week). Snap to 15 min.
- Calendar selection in Settings → Calendars: grouped by source (iCloud, Google, Exchange…), per-calendar toggle with that calendar's color. Selection is stored per device.
- Implementation (prompt 13): sidebar → Agenda; mode remembered per device; ⌘1–⌘5. Merge, column-packing layout,
  ranges and drag math are pure (`Agenda.swift`, 30+ tests) and run off the main actor. The agenda gets the full width
  (sidebar + agenda), with the task editor in an inspector. Clicking an empty slot opens Quick Add with that day and
  half-hour. An Unscheduled tray (bottom, collapsible) lists open undated tasks (`TaskQueries.unscheduled`) as draggable chips; grid slots, the all-day row, month days, Timeline gaps and Anytime accept them, and holding a drag at either edge pages the range.
- Implementation (prompt 12): `CalendarService` wraps `EKEventStore` behind `EventSource` (tests use a fake). Full read
  access is requested the first time Agenda or Settings → Calendars opens. The device stores *hidden* calendar IDs, so
  new calendars show by default. Dismissals are `DismissedEvent(externalID, occurrenceDay)`: `eventIdentifier`
  differs per device and repeating events share IDs, so the server's `calendarItemExternalIdentifier` plus the
  occurrence day identifies one occurrence everywhere. `EventKitReadOnlyTests` fails the build on any EventKit write
  API. Verified: a dismissal on the iPhone reached the Mac within a second of the import.

### 5.8 Organization & appearance
- Create/edit sheets for folders, lists (icon: leading emoji or an SF Symbol; folder) and tags; palette or custom color (D27).
- Sidebar: add menu, drag to reorder folders/lists/tags, drag a list onto a folder (or into its lists) to move it,
  context menus (edit, color, move, duplicate, archive, delete with a summary of what happens), archived lists section
  with restore. Folder collapse is synced (`isCollapsed`). Duplicating a list copies its open tasks.
- Folders, lists and tags support emoji names and one of ~12 curated colors (system palette, legible in light & dark) plus a custom color.
- Lists can pick an SF Symbol or use a leading emoji as the icon.
- Appearance: System / Light / Dark. Theme: System or a named theme with light and dark variants (D50). Accent color choice. All custom colors must meet WCAG AA against row backgrounds in both modes; theme colors are adjusted to meet it against their own backgrounds.

### 5.9 Notifications
- Local `UNUserNotificationCenter` notifications for tasks with a time (or all-day at a configurable "all-day reminder time", default 09:00).
- Actions: Complete, Snooze 10 min / 1 hour, Tomorrow.
- Rescheduler: on launch, on any task change, and on sync import, reconcile pending requests (max 64 on iOS → schedule the soonest 60).
- Notifications are device-local. Every device schedules its own. Setting: notifications on/off per device.
- Implementation (prompt 14, D29): `NotificationPlanner` (pure: offsets, all-day time, soonest 60, DST via wall-clock
  dates, only the current occurrence of a repeat) → `NotificationDiff` against pending requests (stable
  `task-<uuid>-<offset>` IDs; snoozes are `snooze-…`, removed when their task is done) → `NotificationScheduler`.
  Reconciles on launch, user saves (debounced), sync imports, clock/time-zone changes and settings changes. Timed
  tasks without reminders notify at the due time (setting); all-day ones only if "remind about all-day tasks" is on.
  Permission is requested on the first user edit that needs a reminder, never at launch. Actions go through
  `NotificationActionHandler` (Complete advances repeats; Tomorrow keeps the time).

### 5.10 Widgets & App Intents
- Widgets: Today (small/medium/large), Upcoming (medium/large), and on iOS Timeline (small/medium/large/extra
  large, Lock Screen): the rest of today's timeline with tasks, calendar events and free time (D49). Interactive
  checkbox via App Intent.
- App Intents: Add Task (with NL string), Complete Task, Reschedule Task, Move Task to List, Set Task Priority, Add /
  Remove Tag, Search Tasks, Get Today's / Overdue Tasks, Get Tasks in List, Open Task, Open List, New Task (opens Quick
  Add via `dayline://new`). Ten are App Shortcuts ("Add a task in Dayline", "What's overdue in Dayline", "What's in
  <list> in Dayline"…), so they're available to Siri, Spotlight and the Action button; the rest are in the Shortcuts
  app. Add Task asks "What's the task?" and runs the answer through the quick-add parser: the voice path. Write intents
  return the updated task, so they chain in Shortcuts (e.g. Get Today's Tasks → Use Model → Reschedule Task) (D45).
- Spotlight: open tasks and lists are indexed as App Intents entities (`IndexedEntity`), so they're searchable and
  Siri / Apple Intelligence can refer to them; tapping one opens it (D45).
- Both widgets are configurable (`TaskWidgetConfiguration`): all tasks, one list or one tag. Today also offers the
  accessory families on iOS (Lock Screen). Rows show priority-coloured checkboxes, overdue dates in red, times, and the
  list colour dot when that setting is on; the accent comes from settings. Entries come from `WidgetData` (package,
  tested); completion runs `CompleteTaskIntent` in the widget process, so repeats advance as in the app (D31).

### 5.11 Import / export
- Export: full JSON (versioned schema, includes everything) via share sheet / save panel.
- Import: Dayline JSON (round-trip), Todoist CSV/backup export, TickTick CSV backup. Show a preview with counts and warnings before writing anything.
- Both live in Settings → Import & Export. The format and every importer's field mapping (and what's dropped) are in
  `docs/EXPORT_FORMAT.md` (D32). After an import, **Undo Import** deletes exactly what it created.

### 5.12 Settings
- **General:** default list for new tasks, start of week, default view on launch.
- **Tasks:** default priority, reset subtasks on repeat (on), completed tasks visibility, auto-complete parent when all subtasks done (off).
- **Rollover:** enabled, day ends at, default action.
- **Agenda & Calendars:** calendar selection, show dismissed, default duration, week starts on.
- **Notifications:** enabled, all-day reminder time, default reminder offset.
- **Appearance:** appearance (system/light/dark), theme, accent, compact rows, show list color in rows.
- **Sync & Privacy:** iCloud status (account, last sync, error surface), ADP explainer, export/import, reset local data.
- **About:** version, license, GitHub link, acknowledgements.

**Synced vs device-local (D16, D28, D30).** `SettingsRegistry` is the single list. Synced through iCloud key-value
storage: default list, week start, default priority, show completed, auto-complete parent, reset subtasks on repeat,
day ends at, rollover on/default, default duration, show dismissed events, remind at due time, remind all-day tasks,
all-day reminder time, default reminder, appearance, theme, accent, compact rows, list color in rows. Device-local
(`UserDefaults` only): reminders on this device, launch view, iCloud Sync switch, hidden calendars, sidebar section
expansion, last rollover check day.

## 6. Non-functional
- Accessibility: Dynamic Type, VoiceOver labels on every control, Reduce Motion respected, full keyboard navigation on macOS (⌘N new task, Space toggle complete, ⌘1–5 agenda views, ⌘F search).
- Performance: 10k tasks with smooth list scrolling; parser < 5 ms per keystroke.
- Localization-ready (String Catalogs), English only in v1. The parser is English-only in v1.
- Tests: package logic ≥ 85% line coverage; snapshot/UI tests for key flows are optional.

## 7. Milestones
- **M1 (v1):** prompts 01–18 in `docs/prompts/`.
- **M2:** Mac global quick-add hotkey, repeat-from-completion (`every!`), completion history & stats, repeat end conditions, search improvements.
- **M3 (portability):** introduce a sync abstraction (`SyncBackend` protocol), JSON-based change log, Dropbox/WebDAV backends with client-side E2E encryption (libsodium / CryptoKit), self-hosted Dayline Server with MCP (D47, §9), Google Calendar direct integration.

## 8. Known risks
- **SwiftData + CloudKit reliability.** Sync can fail silently after schema changes or OS updates. Mitigate with additive-only schemas, a visible sync status, `CKContainer.accountStatus` checks, and the JSON export as an escape hatch.
- **Duplicates from concurrent creation** (e.g., the same tag created offline on two devices). Run a dedupe pass on launch and after remote changes: merge tags/lists with identical normalized names, re-pointing relationships.
- **Floating dates vs notifications** across time-zone travel. Re-schedule notifications on `NSSystemTimeZoneDidChange`.
- **Notification cap** (64 pending on iOS).
- **No server push for self-hosters.** A self-hosted server can't send APNs pushes to the App Store app without
  the app's signing key, so server sync relies on launch/foreground pulls, a socket while active and background
  refresh (or a push relay we host later).

## 9. Self-hosted server (D47)

Status: prompts 27–30 built (wire format, server, app backend, MCP); the visual refresh (31) is to come. See
`docs/ROADMAP.md` and `docs/SELF_HOSTING.md`.

**Components.**
- `DaylineWire` (new, Foundation-only): the export record types (D32) plus operations, the hybrid logical clock and
  per-field merge. Shared by the apps and the server.
- `DaylineServer` (new Swift package, Linux): Hummingbird HTTP, SQLite, accounts and tokens, the op-log sync API, the
  MCP endpoint and the admin UI. One container image (multi-stage `swift` build, slim runtime, amd64/arm64), data on
  a mounted volume, configured by environment variables.
- Apps: a `SyncBackend` protocol with `CloudKitSyncBackend` (today's behaviour) and `ServerSyncBackend`;
  `SyncController` holds both and the device's `SyncService` (iCloud, server or off). The choice is device-local and
  read at launch (it replaces the old iCloud switch, which still decides when nothing is chosen): with the server or
  off, the same on-disk store opens without CloudKit and preferences stay off the iCloud key-value store. Switching
  to a server uploads the local store on the first sync. Sign-in: server address (or an invite link, which creates
  the account), username and password; the device token is in the keychain (this device only), the address and
  username in the defaults, and the sync state (`ServerSyncState`: clock, cursor, merged replica) in
  Application Support. Signing out keeps the tasks and forgets the state. Reset Local Data is off while signed in.

**Sync model.** Local changes are found by comparison, not recorded as they happen: the widget and share extension
write from other processes, and imports, dedupe and rollover write outside the repositories, so a write-time outbox
would miss changes. At sync time `ServerBackend` exports the store, turns it into a `WireSnapshot` (flat fields per
entity; subtasks and settings are entities of their own) and `ChangeDetector` diffs it against the snapshot it last
synced, giving `SyncOperation`s (set one field, or delete). Each set is stamped by the device's `HybridClock` from the
entity's `updatedAt`, so an offline edit keeps its edit time. It pushes those and pulls ops newer than its cursor; a
`Replica` merges them (per field, the later stamp wins; a delete is final, and `apply` is order-independent and
idempotent). The merged snapshot goes back into the store, repairing references to deleted entities the way the delete
rules would (task → Inbox, list → no folder, tag dropped, orphan subtask removed). Tag membership is one field
(`tagIDs`), so two devices tagging one task offline keep the later set. The server stores
ops per account and a materialized current state for MCP and new devices. Synced settings travel as ops on a
settings entity instead of the iCloud key-value store.

On a device's first sync with an account, entities without their own `updatedAt` (settings, tags, subtasks) keep
the server's values: a new device's defaults would otherwise win. The app syncs at launch, when it comes to the
front, 2 seconds after a save (not the engine's own), every 5 minutes while running, and from iOS background
refresh; there is no push (§8). Writing the merged state back changes models in place by UUID, in one save, and
only what other devices changed, laid over a fresh snapshot so edits made during the network calls survive.

**Server-side rules.** The server applies the same rules as the apps when it is the writer (MCP): completing a
repeating task advances it with `RecurrenceEngine`, quick-add text goes through `QuickAddParser`. Logical day and
rollover need the user's time zone and rollover hour, which are synced settings.

**Accounts.** Isolated datasets, no sharing. The first run creates an admin from environment variables; others join by
invite link. Tokens: device sync tokens, and MCP tokens scoped `read` or `write`. People delete their own account (and
its data) from the apps (Settings → Sync, with the password; App Store 5.1.1(v)) or the Account page; the only
administrator can't. Sign-in throttling is keyed on the normalized username. Pushed clock stamps more than a day
ahead of the server, or with a counter past six digits, are refused: the server's clock is shared by every account.
`compose.yaml` publishes the port on 127.0.0.1 only.

**MCP.** Streamable HTTP at `/mcp`, off until the admin enables it; one JSON response per request (no server-sent
events, nothing to push). Assistant tokens (`dlm_…`) only; a `read` token sees only the reading tools. Browser
requests from another origin are refused (DNS rebinding). Tools mirror the App Intents verbs (D45): `list_tasks`
(today, overdue, upcoming, inbox, all, completed; optionally one list), `search_tasks` (D37 syntax), `list_lists`,
`add_task` (quick-add text; unknown lists and tags are created, as in the apps), `complete_task`, `reschedule_task`,
`move_task`, `set_priority`, `tag_task`, `undo_change`. Days follow the `timezone` argument (default UTC) and the
synced rollover hour. Text people wrote comes back under `untrusted_text`. Nothing deletes.

The server's logic is `AssistantTasks` over the account's materialized export. An edit writes only the entities it
changed, as operations stamped by the server's clock, and records them (`assistant_changes`: entity before and
after). Undo, from `undo_change` or the Account page, sets back each field still holding the assistant's value and
removes created entities not edited since; later edits by anyone are kept.

**Out of scope.** Web and Android clients, sharing, server access to calendars, Dropbox/WebDAV backends (until there is
demand).
