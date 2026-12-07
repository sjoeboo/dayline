# Changelog

All notable changes to Dayline. The format follows [Keep a Changelog](https://keepachangelog.com/), and versions
follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Mac: a **menu bar icon**. Click it for Quick Add under the icon, or choose a menu of today's tasks instead
  (Settings → General). Turn it off there.
- **Dayline Server**: sync through a server you run instead of iCloud (Settings → Sync & Privacy → Sync With).
  One container, private accounts, invite links and a web admin page; your tasks come with you on the first sync.
  See [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md).
- **Assistants over MCP** (Dayline Server): give Claude or another assistant a token to list, search, add, complete,
  reschedule, move, prioritise and tag your tasks. Every change shows on your account page with an Undo button;
  assistants can't delete anything.
- **A new look**: tasks are cards, Today opens with a ring showing how much of the day is done and the time planned,
  and in Today a timed task's card grows with its duration. Timed tasks show their range ("10:00 – 11:30 AM").
- Fewer taps: **Reschedule** on the Overdue heading moves every overdue task at once; tap a task's date to
  reschedule it without opening it; a task's details have Today / Tomorrow / Next Week / None buttons under the date.
- Undo after checking a task off: a "Completed … Undo" bar appears for a few seconds. A repeating task goes back to
  the occurrence you checked, with its subtasks as they were.
- A **Timeline** widget for iPhone and iPad (small to extra large, and the Lock Screen): the rest of today's tasks
  and calendar events with the free time between them and a now line, just like the Agenda's Timeline. Check tasks
  off in place; tap to open the Timeline.
- Widgets: tap a task to open it, tap **+** to add one, and see "+3 more" when a list doesn't fit. Checking a task
  off in a widget shows the tick straight away. The small Today widget shows a big count, how many are late, and the
  next two tasks.
- Each view remembers its sort, on every device. Today, Upcoming and All now open sorted by date; the Inbox and
  lists keep your manual order.
- A user guide in the README, with screenshots of iPhone and iPad in light and dark.
- Checklist lists for groceries, packing or gift ideas (a list's Type in Edit List). They stay out of the agenda's
  Unscheduled drawer, Completed and your stats, and checked items stay at the bottom with **Uncheck All** to reuse
  the list.
- iPhone Action button, Control Center and Lock Screen: a **New Task** control opens Quick Add ready to type
  (Settings → Action Button → Controls → Dayline).
- Mac and iPad: Open in New Window for any list (its own search, sort and selection).
- Share to Dayline from Safari and other apps (iPhone, iPad, Mac): the title becomes a task (dates, #lists and @tags
  work) with the link in its notes. On the Mac, Services → Add to Dayline adds selected text.
- Search looks through every task, not just the list you're in.
- Mac: a global Quick Add shortcut (default ⌃⌥Space; Settings → General) opens a small floating window over any
  app.
- Search tokens: `#list`, `@tag`, `!3`/`p1`, `due:today|tomorrow|overdue|week|none`, `is:done|open|repeating`;
  words now match in any order.
- Completion history and stats at the top of **Completed**: today, this week, your streak, the last two weeks as
  a chart, and the repeating tasks you do most. History is included in exports. (It starts from this version.)
- Repeats can count from completion ("water ferns every! 3 days") and end on a date ("until dec 31") or after a
  number of times ("5 times"); the repeat editor has Repeat From and Ends rows. TickTick imports keep their
  end dates and counts.
- Agenda **Unscheduled** tray: undated tasks as chips to drag onto a time slot, the all-day row, a month day, a
  Timeline gap or Anytime. While it's open, hold a dragged task at either edge to change weeks.
- Timeline drag: long-press a task's node and drag to move it, or start on the grip at its bottom to change its
  length (15-minute steps, live time readout). Drag an Anytime task onto free time to schedule it there.
- Agenda paging follows your finger: swipe and the range slides off as the next slides in (‹ › and Today slide
  too; Reduce Motion crossfades). Switching views crossfades.
- Every sheet shows its grabber, so it's clear it can be swiped down; Settings on iPhone has a Done button.
- Task rows show their list's colour as a bar on the left edge in Today, Upcoming, Inbox, All, tags and search
  (not in the list's own view). Turn it off with Settings → Appearance → Show list color in rows.
- Agenda **Timeline** view: your day as one vertical line, with free time between items (tap it to add a task
  there) and a marker for now.

- **New Task** shortcut that opens Quick Add, for the Action button; Siri phrases "New task in Dayline" and
  "Complete a task in Dayline". "Add a task in Dayline" (voice) also answers to "Remind me in Dayline".

### Changed
- Notes show formatted; tap them (or the pencil) to edit. The Edit / Preview switch is gone.
- Priority in a task's details is four buttons, the chosen one in its colour.
- Undo after checking a task off also works in the Agenda, and with ⌘Z on the Mac (or shake on iPhone).
- Selecting several tasks on Mac or iPad shows Complete, Today, Tomorrow, Move to, More and Delete as buttons.
- The morning "unfinished tasks" sheet opens at half height when there are only a few.
- An empty Today offers **Plan from Upcoming** and **Check the Inbox**.
- iPhone: the smart lists are now a grid of coloured tiles with counts (and how many are late on Today), so your
  folders and lists start on the first screen.
- A collapsed folder shows how many open tasks its lists hold.
- Task details: the title isn't repeated in the bar above it, and tags sit in one row with the field to add more.
- iPhone: a full swipe left on a task now moves it to tomorrow. Delete is still in the swipe, one tap away.
- Task rows are calmer: under a "Today" or day heading a task shows just its time, the list colour is the bar at the
  row's edge (no extra dot), priority shows as `!`–`!!!` as well as colour, and rows are a little tighter on iPhone.
- The Lock Screen Today widget shows each task's time.
- The "+" / ⌘N sheet adds one task: **Add** (or Return) saves it and closes; **Cancel** discards. While there's
  typed text, swiping the sheet down doesn't throw it away. The "New Task" row at the end of each list still adds
  one after another.

### Fixed
- Mac: the app no longer crashes at launch (or when it comes to the front) with the menu bar icon on.
- Tapping a reminder notification opens its task again. So do task links from widgets and Spotlight, and the
  Mac's Quick Add "open" button: the task's list shows with the task selected, instead of the list alone. On a Mac,
  a notification tap opens a window if every window was closed.
- Mac: the sidebar keeps the width you drag it to in every view, and after hiding it or relaunching. It also
  starts a little wider.
- Quick add understands more ways to say when: `mon-fri`, `M-F`, `monday through friday` and `tue to thu` repeat on
  those days; `on the weekend` and `next weekend` are dates; and `every weekday morning` sets the time. "Monday
  through Friday" used to leave "monday through" in the title.
- Undo after deleting tasks: a "Deleted … Undo" bar appears, and ⌘Z works too. Deleting used to be immediate and
  final, even for many tasks at once.
- Quick add no longer crashes on out-of-range numbers ("for 1e400 hours", "in 9999 years"); Todoist import had
  the same crash for such dates.
- Mac: Import and Export can read and write the file you pick (the sandbox had refused it).
- Reset Local Data keeps the device's sync choice; it used to turn iCloud sync back on at the next launch.
- Dayline Server: delete your own account from Settings → Sync or the Account page.
- Dayline Server: sign-in throttling can't be sidestepped by changing a username's case or spacing; a device with
  a wildly wrong clock can no longer skew (or crash) the server's clock for every account; invite links are checked
  before any password hashing; passwords over 72 bytes, which bcrypt would cut short, are refused; and
  `compose.yaml` publishes the server on 127.0.0.1 only (set `DAYLINE_BIND=0.0.0.0` to reach it from elsewhere).
- Mac: every Settings tab fits in the window again, so Sync, Data and About are reachable (they had fallen into
  an overflow menu that showed them greyed out).
- The week and day grids open at the current time again instead of midnight.
- iPad and Mac: a selected row's "today" date no longer disappears into the selection colour.
- iPad: the agenda's views are in the title menu; the toolbar no longer shows a second calendar button.
- Checked checklist items no longer fill the Completed list.
- Mac and iPad: the agenda's view switcher disappeared when the window was narrow. It's now a View menu next to
  the paging buttons (it folds into the toolbar's overflow menu instead of vanishing); ⌘1–⌘6 still work.
- Agenda grid: short tasks sharing a column with another item showed no title. The title now takes priority, the
  repeat icon moved onto the time line, narrow blocks drop the checkbox (complete from the context menu), and the
  resize handle only shows on hover (Mac) or on blocks tall enough for it.
- On the Mac, task titles and subtasks showed a "Title"/"Subtask" label with the text pushed to the right edge.
  Text fields in forms now sit next to their checkbox, left-aligned. Subtask circles use Dayline's accent colour.
- Long-pressing a list inside a folder showed the folder's menu, so Delete removed the folder. Each row now has its
  own menu.
- A list named with a leading emoji (e.g. "🧹 Chores") had no way to change its icon. The editor now always shows
  an Emoji field and the symbol grid; picking either replaces the other.
- On iPhone the agenda was stuck in Week view; tap the title to switch views. Previous, Today and Next are in the
  bottom bar.

## [1.0.0] - 2026-12-01

First release, for iPhone, iPad and Mac.

### Added
- **Tasks:** lists in folders, tags, priorities, notes in Markdown, subtasks, dates with optional times and
  durations, reminders. Sort by manual order, date or priority; filter by tag; search.
- **Quick add:** natural-language capture ("pay rent every month on the 1st #Home !3") with live highlights you can
  tap to undo, from every list, ⌘N, and the "+" that's always one tap away.
- **Repeating tasks:** daily, weekdays, weekly on chosen days, every N weeks, monthly by date or Nth weekday, yearly,
  with month-end handling and readable summaries.
- **Schedule picker:** type a date, quick chips, a compact month grid, time and duration, repeat and reminders.
- **End-of-day rollover:** when your day ends, choose what happens to unfinished tasks.
- **Agenda:** list, day, 3-day, week and month views with your calendars (read-only), drag to reschedule and resize,
  and per-device calendar selection. Dismiss events in Dayline without touching the calendar.
- **Notifications:** local reminders with Complete, Snooze and Tomorrow actions, planned per device.
- **iCloud sync:** private CloudKit database, synced settings, duplicate merging, and a status you can see.
- **Widgets and Shortcuts:** Today and Upcoming widgets (configurable, interactive checkboxes, Lock Screen), App
  Intents for adding, completing and opening lists, and Siri phrases.
- **Import and export:** full Dayline JSON export ([format](docs/EXPORT_FORMAT.md)); import from Dayline, Todoist
  (CSV) and TickTick (backup CSV) with a preview and Undo Import.
- **Settings:** general, tasks, end of day, agenda and calendars, reminders, appearance, sync and privacy, import and
  export, about.
- **Accessibility:** VoiceOver labels and actions on rows and agenda items, Dynamic Type through AX5, Increase
  Contrast colors, Reduce Motion, full keyboard control on Mac.
- Welcome cards on first launch.
