# Dayline

**A calm, native task manager for iPhone, iPad and Mac.** Type a task the way you'd say it, see your day next to your
calendar, and let iCloud keep every device in step. No account, no analytics, open source (MIT).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ipad-week-dark.png">
    <img src="docs/images/ipad-week-light.png" width="620" alt="Dayline on iPad: the sidebar and a week agenda with tasks, a holiday and the Unscheduled drawer">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-timeline-dark.png">
    <img src="docs/images/iphone-timeline-light.png" width="186" alt="Dayline on iPhone: today's timeline with free time between tasks">
  </picture>
</p>

- **Quick add that understands you.** `dinner with Sam friday 7pm for 2h #Errands !2` becomes a task on Friday at
  7 PM, two hours long, in Errands, medium priority.
- **An agenda with six views.** List, Day, 3 Days, Week, Month and a Timeline that shows the free time between tasks.
  Drag tasks to reschedule or resize them, and drop undated ones in from the Unscheduled drawer.
- **Repeats that behave.** Every weekday, the last Friday, every 3 days *after you finish*, until a date, or 10 times.
- **Lists, folders, tags and checklists.** Colours and emoji or SF Symbol icons, plus checklist lists for groceries
  and packing.
- **Everywhere you need it.** Widgets, the iPhone Action button, Control Center, Siri, the share sheet, and a global
  Quick Add shortcut on the Mac.
- **Private sync.** Your data lives on your devices and in your own iCloud. Nothing is sent anywhere else.

> **Status:** 1.0. What changed: [CHANGELOG.md](CHANGELOG.md). What's next: [docs/ROADMAP.md](docs/ROADMAP.md).

## Contents

- [User guide](#user-guide)
  - [Adding tasks](#adding-tasks)
  - [Today, Upcoming and the other smart lists](#today-upcoming-and-the-other-smart-lists)
  - [The agenda](#the-agenda)
  - [Task details](#task-details)
  - [Lists, folders, tags and checklists](#lists-folders-tags-and-checklists)
  - [Completed and your stats](#completed-and-your-stats)
  - [When the day rolls over](#when-the-day-rolls-over)
  - [Searching](#searching)
  - [Outside the app: widgets, Action button, Siri, sharing](#outside-the-app-widgets-action-button-siri-sharing)
  - [On the Mac and iPad](#on-the-mac-and-ipad)
  - [Sync, import and export](#sync-import-and-export)
  - [Settings](#settings)
- [Privacy](#privacy)
- [Building from source](#building-from-source)

---

## User guide

### Adding tasks

Tap **+** (or press **⌘N**) and type. Dayline reads dates, times, durations, repeats, lists, tags and priority as you
type, highlights each part, and shows it as a chip underneath. If it guesses wrong, tap the chip's **×** and that
part stays plain text. Press **Add** or Return to save. Every list also has a **New Task** row at the bottom for
adding several in a row.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-quickadd-dark.png">
    <img src="docs/images/iphone-quickadd-light.png" width="260" alt="The New Task sheet with highlighted date, time, duration, list, priority and tag">
  </picture>
</p>

| Type | You get |
| --- | --- |
| `today`, `tomorrow`, `tonight`, `this weekend` | That day. "Today" follows your *Day Ends At* setting, so 1 AM can still be "tonight". |
| `friday`, `next tuesday`, `on fri`, `in 3 weeks`, `next month` | Short weekday names need a cue word (`on fri`), so "sat exam prep" stays a title. |
| `dec 12`, `12/24`, `the 15th`, `2026-12-12` | A date. |
| `6pm`, `18:00`, `at 7`, `noon`, `tomorrow morning` | A time. A time on its own means its next occurrence. |
| `for 2h`, `for 90 minutes`, `9-10:30am` | A duration, which is a block's length in the agenda. |
| `every weekday`, `every mon, wed, fri`, `every other week`, `every last friday`, `every month on the 15th`, `yearly` | A repeat. |
| `every! 3 days` | Repeats counted from when you *finish*, not from the due date. |
| `until dec 31`, `10 times` | When a repeat ends. |
| `#Home`, `#"Side Projects"` | A list. A name that doesn't exist yet creates the list (undo removes it again). |
| `@work`, `@🎉` | Tags. New ones are created for you. |
| `!1` … `!3` or `p1` … `p3` | Priority, low to high (`p1` is highest, as in Todoist). |

Tab completes a list or tag name from the suggestions. More examples are in
[QuickAddParserTests](Packages/DaylineKit/Tests/DaylineParsingTests/QuickAddParserTests.swift).

### Today, Upcoming and the other smart lists

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-today-dark.png">
    <img src="docs/images/iphone-today-light.png" width="240" alt="Today: the progress ring, an overdue task and today’s tasks as cards">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-upcoming-dark.png">
    <img src="docs/images/iphone-upcoming-light.png" width="240" alt="Upcoming, grouped by day">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-sidebar-dark.png">
    <img src="docs/images/iphone-sidebar-light.png" width="240" alt="The sidebar with smart lists, folders and lists">
  </picture>
</p>

- **Inbox:** tasks with no list.
- **Today:** due today, plus anything overdue at the top.
- **Upcoming:** the next two weeks, grouped by day.
- **All:** every open task.
- **Completed:** what you've finished, with your stats (below).
- **Agenda:** your tasks and calendar on a timeline (below).

Each row shows the checkbox (tinted by priority), the date, a repeat icon, the list, tags and subtask progress. A
coloured bar on the left shows the list's colour (Settings → Appearance → *Show List Color in Rows*).

On iPhone, **swipe right** to complete. **Swipe left** to delete or schedule (Today, Tomorrow, Next Week,
or *Schedule…* for the full picker). Long-press a row for every action: priority, move, tags, duplicate. Tap **Edit**
to select several tasks and act on them all at once. Use **View Options** (⋯) to change the sort, show completed
tasks, or filter by tag. Each view remembers its own sort on all your devices. Today, Upcoming and All start sorted
by date; the Inbox and your lists start in your own (manual, drag-to-reorder) order.

### The agenda

The agenda puts your dated tasks and your calendar events in one place. Change the view from the title menu
(**Nov 29 – Dec 5 ⌄**). On the Mac, use the View button or **⌘1–⌘6**.

| View | Shows |
| --- | --- |
| **List** | Day-by-day list of what's coming. |
| **Day / 3 Days / Week** | Hour grid with an all-day row. Drag a block to move it, drag its bottom edge to change the length, and tap an empty slot to add a task at that time. |
| **Month** | The month at a glance, with each day's tasks and events. |
| **Timeline** | Your day as a vertical line: each task as a block, the **free time** between them (tap it to fill it), and *Anytime* tasks below. Long-press a block to drag it to a new time or onto a free gap. |

Swipe sideways (or use **‹ Today ›**) to move by a day or a week, and **Go to Date** (calendar icon) to jump.

**The Unscheduled drawer** at the bottom holds open tasks with no date. Drag one onto a day, a time slot or a free
gap to schedule it. Hold it at the edge to page to the next week. Checklists stay out of the drawer (see below).

**Calendar events** come from the calendars on your device: iCloud, Google, Exchange, anything in the Calendar app.
Dayline only reads them; it never changes your calendars. Choose which calendars to show in
Settings → Calendars. Dismiss an event you don't care about from its details. Dismissed events are hidden only in
Dayline (*Show Dismissed Events* brings them back).

### Task details

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-detail-dark.png">
    <img src="docs/images/iphone-detail-light.png" width="260" alt="A task's details: list, priority, date, tags, subtasks and notes">
  </picture>
</p>

Tap a task to open it. Every field saves as you go:

- **Title.** Tap it to edit.
- **List**, **Priority** (none, `!`, `!!`, `!!!`) and **Tags.**
- **Date:** opens the scheduler, with quick choices (Today, Tomorrow, This Weekend, Next Week), a calendar, a time,
  a duration, reminders and the repeat editor (*Repeat From:* due date or completion; *Ends:* never, on a date,
  after a number of times). You can also type a date there ("next fri 3pm").
- **Subtasks:** check them off, reorder them, or **Complete All**. When a repeating task comes around again, its
  subtasks reset (you can change that in Settings).
- **Notes** in Markdown, with **Edit** and **Preview**. Checkboxes (`- [ ]`) work in the preview.

**Reminders** are notifications at the due time, or a set time before it, and the defaults are in Settings →
Reminders. From a notification you can **Complete** or **Snooze**. Completing a task clears its pending reminders.

### Lists, folders, tags and checklists

Create lists and folders from the sidebar (the folder button, or **+** → New List). Long-press (or right-click) a
list to edit, recolour, move, duplicate, archive or delete it. Deleting a folder keeps its lists. A list's icon can be
an **emoji** at the start of its name ("🏠 Home") or any **SF Symbol** from the picker. **Tags** (`@work`) work across
lists and get their own place in the sidebar.

**Checklists.** Set a list's **Type** to *Checklist* (Edit List → Type) for things you check off instead of
schedule: groceries, packing, gift ideas.

- Its items stay out of the agenda's Unscheduled drawer and out of your completion stats.
- Checked items stay at the bottom under **Checked**, ready to reuse. **Uncheck All** brings the whole list back for
  next week's shop. **Clear** deletes the checked items.
- An item can still have a date if you type one, and then it shows in Today like any task.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-checklist-dark.png">
    <img src="docs/images/iphone-checklist-light.png" width="240" alt="A Groceries checklist with checked items under Checked, with Uncheck All and Clear">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-editlist-dark.png">
    <img src="docs/images/iphone-editlist-light.png" width="240" alt="Edit List: name, folder, Type (Tasks or Checklist), colour and icon">
  </picture>
</p>

### Completed and your stats

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-completed-dark.png">
    <img src="docs/images/iphone-completed-light.png" width="240" alt="Completed: today, this week, streak and a two-week chart">
  </picture>
</p>

**Completed** opens with how many tasks you finished today and this week, your current streak, and a chart of the
last two weeks. Every occurrence of a repeating task counts. Below are your most recent completions. Tap a checkbox
to reopen a task, which also takes it back out of the stats.

### When the day rolls over

When a new day starts and tasks from yesterday are still open, Dayline offers to move them: to **Today**,
**Tomorrow**, or **Leave** them overdue, for all of them or task by task. *Default Choice* (Settings → End of Day)
picks what's preselected. Rescheduled tasks keep
their time, and their subtasks are unchecked. If you work late, set **Day Ends At** (for example 3 AM) so "today"
lasts until then.

### Searching

Pull down (or **⌘F**) to search every task, whatever list you're in. Words match in any order. Add filters:

| Filter | Matches |
| --- | --- |
| `#Home` | tasks in a list |
| `@work` | tasks with a tag |
| `!3` or `p1` | a priority |
| `due:today`, `due:tomorrow`, `due:overdue`, `due:week`, `due:none` | by date |
| `is:done`, `is:open`, `is:repeating` | by state. `is:done` includes completed tasks. |

### Outside the app: widgets, Action button, Siri, sharing

- **Widgets:** *Today* (what's due, with overdue, and you can check tasks off in the widget) and *Upcoming* (the next
  seven days). Home Screen, Lock Screen, StandBy and the Mac desktop. On iPhone and iPad, *Timeline* shows the rest
  of your day as in the Agenda: tasks and calendar events in order, the free time between them, and where you are
  now.
- **Action button (iPhone 15 Pro and later):** Settings → Action Button → **Controls** → Dayline → **New Task**.
  One press opens Quick Add, ready to type. The same control works in **Control Center** and on the **Lock
  Screen**.
- **Siri and Shortcuts:**

  | Say or run | Does |
  | --- | --- |
  | "Add a task in Dayline" | asks what to add and saves it without opening the app (dates, `#lists` and tags work) |
  | "New Dayline task" | opens Quick Add |
  | "Complete a task in Dayline" | checks one off |
  | "What's on my Dayline today" | reads out today's tasks |
  | "Open Groceries in Dayline" | opens a list |

  Set the Action button to **Shortcut → Dayline → Add Task** to add by voice instead.
- **Share sheet:** share a page or text from Safari or another app to **Dayline**. The title becomes a task (dates,
  `#lists` and `@tags` work), with the link in its notes.
- **Links:** `dayline://today`, `dayline://new`, `dayline://list/<id>`, `dayline://task/<id>`.

### On the Mac and iPad

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ipad-today-dark.png">
    <img src="docs/images/ipad-today-light.png" width="720" alt="Dayline on iPad with sidebar, task list and task details side by side">
  </picture>
</p>

The sidebar, list and details sit side by side. Select several tasks with ⌘ or ⇧ and act on them together.
**Open in New Window** (on a list's menu) gives a list its own window with its own search and selection.

On the Mac, **⌃⌥Space** opens a small **global Quick Add** window over any app. Change or turn off the shortcut in
Settings → General. Select text anywhere and choose **Services → Add to Dayline** to make it a task.

| Shortcut | Action |
| --- | --- |
| ⌘N | New task |
| ⌘F | Search |
| ⌥⌘1 … ⌥⌘5 | Inbox, Today, Upcoming, All, Completed |
| ⌥⌘6 | Agenda |
| ⌘1 … ⌘6 | Agenda as List, Day, 3 Days, Week, Month, Timeline |
| ⌘Return or Space | Complete the selected tasks |
| ⇧⌘D | Schedule… |
| ⌃⌘T / ⌃⇧⌘T | Due today / due tomorrow |
| ⌃⌘1 … ⌃⌘3, ⌃⌘0 | Priority low … high, none |
| ⌘D | Duplicate |
| ⌘⌫ | Delete |
| ⌘Z | Undo |
| Double-click or Return | Open the task and edit its title |

On iPad with a keyboard, hold **⌘** to see these.

### Sync, import and export

**iCloud sync** is on when you're signed in to iCloud. Tasks go through your own private CloudKit database, and
preferences through iCloud key-value storage. If the same task is changed on two devices, the later change wins.
Turn sync off on a device in Settings → Sync & Privacy. A cloud icon in the sidebar shows when sync is off or has
a problem.

**Import** (Settings → Import & Export):

- **Todoist:** a project's CSV export (*Export as CSV*). Sections become lists, and indented rows become subtasks.
- **TickTick:** the CSV backup (Settings → Backup & Import → Generate backup).
- **Dayline JSON:** a Dayline export, merged by ID (skip or overwrite items that already exist; optionally restore
  settings).

Dayline shows a preview before anything is written, and the whole import can be **undone**.

**Export** (Settings → Import & Export) writes everything, including completion history and settings, to one JSON file.
The format is documented in [docs/EXPORT_FORMAT.md](docs/EXPORT_FORMAT.md).

### Settings

| Section | What's there |
| --- | --- |
| General | Default list, start of week, the view to open to, the Mac Quick Add shortcut |
| Tasks | Default priority, show completed tasks, subtasks on repeat, complete a task when all its subtasks are done |
| End of Day | Day Ends At, offer to reschedule overdue tasks, the default choice |
| Agenda & Calendars | Default block length, which calendars to show, dismissed events |
| Reminders | Reminders on this device, remind at the due time, default reminder, all-day reminder time |
| Appearance | Theme, accent colour, compact rows, list colour in rows |
| Sync & Privacy | iCloud sync on this device and its status, privacy details |
| Import & Export | Import from Todoist, TickTick or Dayline; export everything |
| About | Version, license, acknowledgements |

Most settings sync between your devices. A few, like notifications and the Mac shortcut, are per device. On the Mac, three tabs have
shorter names: **Calendars**, **Sync** and **Data**.

## Privacy

No accounts, no analytics, no tracking, and nothing is sent to the developer. Your tasks live on your devices and in
your own iCloud. Calendar access is read-only and optional. Details: [docs/PRIVACY.md](docs/PRIVACY.md).

## Building from source

Requirements: **Xcode 27** or later (iOS 27 / macOS 27 SDKs; App Store Connect requires them from April 2027). The apps still run on iOS/macOS 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

The Xcode project is **generated** from `project.yml` and isn't committed:

```bash
xcodegen generate
open Dayline.xcodeproj
```

Run `xcodegen generate` again whenever `project.yml` changes or you add or remove files.

### Signing

To run on a device or use iCloud, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored) and
set your `DEVELOPMENT_TEAM`. If you don't own the `dev.dayline.*` identifiers, override the bundle ID, app group and
iCloud container there too. With a free Apple ID (Personal Team), see the notes at the bottom of that file: the app
runs on your own devices, without iCloud sync or the shared widget store.

With no team at all, build with `Config/NoSigning.xcconfig` (ad-hoc signing, no entitlements, no CloudKit). It runs
on the Mac and in the simulator:

```bash
xcodebuild -scheme Dayline -destination 'platform=macOS' -xcconfig Config/NoSigning.xcconfig build
```

For a populated, throwaway store in the simulator, launch a Debug build with `-DaylineInMemory -DaylineSeedSampleData`.
iCloud setup and the sync test script are in [docs/SYNC.md](docs/SYNC.md).

### Tests and formatting

All headless logic lives in the Swift package `Packages/DaylineKit`, covered by Swift Testing:

```bash
swift test --package-path Packages/DaylineKit
```

UI tests run in the iOS simulator:

```bash
xcodebuild test -scheme Dayline -destination 'platform=iOS Simulator,name=iPhone 17' -xcconfig Config/NoSigning.xcconfig
```

Formatting uses [swift-format](https://github.com/swiftlang/swift-format), which comes with the Swift toolchain
(config in `.swift-format`):

```bash
swift format lint --strict --recursive App Widgets Shared Share UITests Packages/DaylineKit/Sources Packages/DaylineKit/Tests
```

### Docs

- [docs/PROJECT.md](docs/PROJECT.md): the product spec and the decision log
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how it's put together
- [docs/SYNC.md](docs/SYNC.md): iCloud setup and testing
- [docs/EXPORT_FORMAT.md](docs/EXPORT_FORMAT.md): the JSON export format
- [docs/ROADMAP.md](docs/ROADMAP.md): what's next
- [CONTRIBUTING.md](CONTRIBUTING.md)

## License

[MIT](LICENSE)
