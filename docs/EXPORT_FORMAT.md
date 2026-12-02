# Dayline JSON export format, version 1

Dayline's full export (Settings → Import & Export → Export All Data…), named `Dayline-Export-YYYY-MM-DD.json`. It
holds everything needed to restore an account, and it's the seed of a future sync wire format (PROJECT.md §9), so it
changes deliberately:

- **Within version 1, changes are additive only.** New optional keys may appear; readers ignore keys they don't know.
- Anything that changes the meaning of an existing key needs `"version": 2`. Dayline refuses files newer than it
  understands rather than guessing.
- The code is `DaylineExport` and its records in `Packages/DaylineKit/Sources/DaylineImport/ExportFormat.swift`. Keep
  the two in step.

## Conventions

| Thing | Encoding |
|---|---|
| IDs | Upper-case UUID strings. Stable forever; imports merge by them. |
| Timestamps | UTC ISO 8601 with exactly three fractional digits, `2026-12-01T12:00:00.000Z`. Rounded to the millisecond, so export → import → export is byte-identical. |
| Due days | Floating `yyyy-MM-dd` with no time zone: "December 3rd" wherever you are (PROJECT.md D3). |
| Times of day | Minutes after midnight (`dueMinute`, `0…1439`). |
| Optional values | Left out when empty. |
| Output | Pretty-printed, keys sorted, records sorted by `sortOrder` then `id`. |

## Top level

```json
{
  "format": "dayline-export",
  "version": 1,
  "exportedAt": "2026-12-01T12:00:00.000Z",
  "generator": "Dayline 1.0 (macOS)",
  "folders": [], "lists": [], "tags": [], "tasks": [], "dismissedEvents": [], "completions": [],
  "settings": {}
}
```

`format` and `version` are required. Every collection may be left out, in which case it's empty. `generator` is only
informational.

## Records

**Folder:** `id`, `name`, `colorHex?` (palette key such as `"blue"` or `#RRGGBB`), `sortOrder` (number), `isCollapsed`,
`createdAt`, `updatedAt`.

**List:** `id`, `name` (may start with an emoji used as its icon), `colorHex?`, `symbolName?` (SF Symbol),
`folderID?` (absent = not in a folder), `sortOrder`, `isArchived`, `kind?` (`"checklist"`; absent = an ordinary task list), `createdAt`, `updatedAt`.

**Tag:** `id`, `name` (without `@`), `colorHex?`, `sortOrder`.

**Task:**

| Key | Type | Notes |
|---|---|---|
| `id` | UUID | |
| `title` | string | |
| `notes` | string | Markdown. Default `""`. |
| `priority` | int | 0 none, 1 low, 2 medium, 3 high. |
| `dueDay` | `yyyy-MM-dd`? | Absent = no date. |
| `dueMinute` | int? | Absent = all day. |
| `durationMinutes` | int? | Meaningful with `dueMinute`. |
| `reminderOffsets` | [int] | Minutes before the due time. `0` = at the due time. |
| `recurrence` | object? | See below. Absent = doesn't repeat. |
| `isCompleted` | bool | |
| `completedAt` | timestamp? | |
| `listID` | UUID? | Absent = Inbox. |
| `tagIDs` | [UUID] | |
| `subtasks` | [Subtask] | `id`, `title`, `isCompleted`, `sortOrder`. |
| `sortOrder` | number | Fractional ordering within the list. |
| `createdAt`, `updatedAt` | timestamp | |

**Recurrence** is the same JSON Dayline stores (`RecurrenceRule`, PROJECT.md D9):

```json
{ "version": 1, "frequency": "monthly", "interval": 2,
  "monthly": { "ordinalWeekday": { "ordinal": -1, "weekday": "fri" } },
  "mode": "fromSchedule", "end": { "kind": "never" } }
```

- `frequency`: `daily`, `weekly`, `monthly`, `yearly`; `interval` ≥ 1.
- `weekdays` (weekly): `["mon", "wed"]`.
- `monthly`: `{ "dayOfMonth": 31 }` (clamps to the month's last day) or
  `{ "ordinalWeekday": { "ordinal": 1…4 or -1, "weekday": "fri" } }`.
- `yearly`: `{ "month": 3, "day": 14 }`.
- `mode`: `fromSchedule` (by the calendar) or `fromCompletion` (one interval after the day it's completed).
- `end`: `{ "kind": "never" }`, `{ "kind": "until", "until": "yyyy-MM-dd" }` or `{ "kind": "count", "count": n }`
  (occurrences left, counting down as each is completed).

**Dismissed event:** `id`, `eventExternalID` (EventKit's external identifier), `occurrenceDay` (`yyyy-MM-dd`),
`dismissedAt`. Calendar events themselves are never exported; they live in the calendar.

**Completion:** `id`, `taskID?` (the task's id, kept even after the task is deleted), `title`, `listID?`,
`completedAt`, `wasRepeating`. One per completion, each occurrence of a repeating task included. Added within v1
(optional; older files import with no history). Merged by `id`, never overwritten.

**Settings:** synced preferences only, by their stored key (`weekStart`, `accentColorHex`, …), as JSON bools,
numbers or strings. Device-local preferences (launch view, notifications on/off, iCloud sync) are never exported.
Unknown keys are ignored on import.

## Importing a Dayline export

Records are matched by `id`. For ones that already exist the user chooses **Keep mine** (skip) or **Replace with the
file's** (overwrite; a task's subtasks are replaced as a whole). Tags that match an existing tag by name reuse it.
Settings are restored only when the user leaves "Restore settings" on. New records can be removed with **Undo
Import**; overwritten ones can't.

## Imports from other apps

Not part of the format, but documented here so it's clear what's dropped.

**Todoist** (project → Export as CSV, one file per project). The project becomes a list named after the file, and
each section a list "Project / Section", all in a new "Imported from Todoist" folder.

| Todoist | Dayline |
|---|---|
| `CONTENT` | Title; `@label` words become tags. |
| `DESCRIPTION` | Notes. |
| `PRIORITY` 1/2/3/4 (p1 highest) | High / Medium / Low / none. A blank cell is treated as none. |
| `INDENT` 2+ | Subtask of the task above (deeper levels flattened, with a warning). Subtasks keep only their name. |
| `DATE` | Read with the quick-add parser (dates, times, "every …"). Unreadable dates are kept in the notes. |
| `DURATION` (minutes) | Duration. |
| `DEADLINE` | A "Deadline: …" line in the notes. |
| `note` rows | Appended to the task's notes. |
| Dropped | `AUTHOR`, `RESPONSIBLE`, `DATE_LANG`, `TIMEZONE`, `meta` (view style), `IS_COLLAPSED`, completed tasks (not in the CSV). |

**TickTick** (web: Settings → Backup & Import → Generate Backup). Lists become "Folder / List" in a new "Imported from
TickTick" folder; TickTick's Inbox goes to Dayline's Inbox.

| TickTick | Dayline |
|---|---|
| `Title`, `Content` | Title, notes. |
| `Is Check list` = Y | `▫`/`▪` lines become open/done subtasks; other lines stay in the notes. |
| `parentId` | Subtask of that task (name and done only). |
| `Tags` (comma-separated) | Tags. |
| `Priority` 0/1/3/5 | none / Low / Medium / High. |
| `Status` 1 or 2 | Completed (`Completed Time` kept). |
| `Due Date`, `Start Date`, `Timezone`, `Is All Day` | Floating due day in that time zone; time unless all day. A start–end block on one day becomes start time + duration. |
| `Reminder` (`TRIGGER:-PT15M`, …) | Reminder offsets before the due time; others dropped with a warning. |
| `Repeat` (RRULE) | Mapped when Dayline can repeat that way (daily/weekly/monthly/yearly, intervals, weekdays, day of month incl. last day, nth weekday, yearly date). `COUNT`/`UNTIL` become the rule's end. Anything else is kept in the notes. |
| `Created Time` | Created date. |
| `Order` | Sort order. |
| Dropped | `Kind` = NOTE becomes an ordinary task; `Column Name`, `Column Order`, `View Mode`, `Is Floating`. |
