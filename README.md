# Dayline

**A calm, native task manager for iPhone, iPad and Mac.** Type a task the way you'd say it, see your day next to your
calendar, and keep every device in step through your own iCloud or a server you run. No accounts, no analytics,
open source (MIT).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/ipad-week-dark.png">
    <img src="docs/images/ipad-week-light.png" width="620" alt="Dayline on iPad: the sidebar and a week agenda with tasks, a holiday and the Unscheduled tray">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-timeline-dark.png">
    <img src="docs/images/iphone-timeline-light.png" width="186" alt="Dayline on iPhone: today's timeline with free time between tasks">
  </picture>
</p>

## Features

- **Quick add that understands you.** `dinner with Sam friday 7pm for 2h #Errands !2` becomes a task on Friday at
  7 PM, two hours long, in Errands, medium priority. Each part is highlighted as you type, and one tap undoes a wrong
  guess.
- **Today, Upcoming and an agenda.** Smart lists for what's due, plus List, Day, 3 Days, Week, Month and Timeline
  views that put your tasks next to your calendar events. Drag to reschedule, and see the free time between tasks.
- **Repeats that behave.** Every weekday, the last Friday, every 3 days *after you finish*, until a date, or 10 times.
- **Lists, folders, tags and checklists.** Colours and icons, Markdown notes, subtasks, and reusable checklists for
  groceries and packing.
- **A gentle end of day.** Unfinished tasks are offered a move to today or tomorrow, and "today" can last past
  midnight if you work late.
- **Everywhere you need it.** Widgets, the iPhone Action button, Control Center, Siri and Shortcuts, the share sheet,
  and a global Quick Add shortcut on the Mac.
- **Private sync, your choice.** iCloud by default, or [your own Dayline Server](docs/SELF_HOSTING.md), which can also
  let AI assistants work with your tasks over MCP. Nothing is ever sent to the developer.
- **Easy to come and go.** Import from Todoist and TickTick; export everything to documented JSON.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-quickadd-dark.png">
    <img src="docs/images/iphone-quickadd-light.png" width="200" alt="The New Task sheet with highlighted date, time, duration, list, priority and tag">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-today-dark.png">
    <img src="docs/images/iphone-today-light.png" width="200" alt="Today: the progress ring, an overdue task and today’s tasks as cards">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-detail-dark.png">
    <img src="docs/images/iphone-detail-light.png" width="200" alt="A task's details: list, priority, date, tags, subtasks and notes">
  </picture>
</p>

## Install

Dayline runs on **iOS 26, iPadOS 26 and macOS 26** or later.

- **Try the beta:** [join on TestFlight](https://testflight.apple.com/join/erdjEMHr) from your iPhone, iPad or Mac.
- **Build it yourself:** see [CONTRIBUTING.md](CONTRIBUTING.md#building-from-source). No Apple developer account
  needed to run it on a Mac or in the simulator.

## Getting started

1. **Add a task.** Tap **+** (or press **⌘N**) and type: `call mom tomorrow 6pm`, `pay rent every month on the 1st`,
   `ship it friday #Work @urgent !3`. The cheat sheet:

   | Type | You get |
   | --- | --- |
   | `tomorrow`, `friday`, `dec 12`, `in 3 weeks` | a date |
   | `6pm`, `at 7`, `tomorrow morning` | a time |
   | `for 2h`, `9-10:30am` | a duration |
   | `weekdays`, `mon-fri`, `every! 3 days` | a repeat (`!` counts from when you finish) |
   | `#List`, `@tag`, `!1`–`!3` | a list, a tag, a priority |

2. **Plan your day.** **Today** shows what's due and overdue; the **Agenda** shows it on a timeline with your
   calendar. Allow calendar access when asked if you want events there (Dayline only reads them).
3. **Bring your tasks.** Settings → Import & Export takes a Todoist or TickTick CSV and shows a preview first. The
   whole import can be undone.
4. **Sync.** Sign in to iCloud on each device and you're done. To use a server instead, see
   [Self-hosting](docs/SELF_HOSTING.md).
5. **Make it yours.** Add the Today widget, set the Action button to *New Task*, pick a theme in Settings →
   Appearance, and set *Day Ends At* if your day runs past midnight.

The [user guide](docs/USER_GUIDE.md) covers everything else: the agenda views, search filters, Siri phrases, the
Mac keyboard shortcuts and every setting.

## Privacy

No analytics, no tracking, no third-party SDKs, and nothing is sent to the developer. Your tasks live on your devices
and in your own iCloud, or on a Dayline Server you choose. Calendar access is read-only and optional. Details:
[docs/PRIVACY.md](docs/PRIVACY.md).

## Self-hosting

Dayline Server is a single container that syncs the apps for one or more private accounts, as an alternative to
iCloud, and can give AI assistants access to your tasks over MCP (every change listed and undoable):

```bash
docker compose up -d          # uses ghcr.io/sjoeboo/dayline-server
docker compose logs dayline   # prints a one-time link to create the administrator
```

Put it behind HTTPS. Setup, backups and the assistant tools: [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md).

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/sjoeboo/dayline/issues). For code, start with
[CONTRIBUTING.md](CONTRIBUTING.md): building from source, signing, tests and how the code is organised. What changed
is in the [CHANGELOG](CHANGELOG.md), and what's next in the [roadmap](docs/ROADMAP.md).

## License

[MIT](LICENSE)
