# Dayline implementation prompts

Paste one prompt per fresh Claude Code session, in order. Each prompt is self-contained but assumes
the previous ones have landed on `main`. The spec lives in [`../PROJECT.md`](../PROJECT.md).

| # | Prompt | Depends on | Rough size |
|---|--------|-----------|-----------|
| 01 | [Bootstrap repo & project](01-bootstrap.md) | — | S |
| 02 | [Data model](02-data-model.md) | 01 | M |
| 03 | [Recurrence engine](03-recurrence-engine.md) | 01 | M |
| 04 | [Natural-language parser](04-nl-parser.md) | 03 | L |
| 05 | [App shell & navigation](05-app-shell.md) | 02 | M |
| 06 | [Task list & task detail](06-task-list-and-detail.md) | 05 | L |
| 07 | [Date/time picker & repeat UI](07-date-picker-and-repeat.md) | 03, 06 | M |
| 08 | [Quick add](08-quick-add.md) | 04, 06 | M |
| 09 | [Folders, lists, tags, colors](09-organization.md) | 06 | M |
| 10 | [iCloud sync hardening](10-icloud-sync.md) | 02, 09 | M |
| 11 | [Rollover prompt](11-rollover.md) | 06 | S |
| 12 | [Calendar integration (EventKit)](12-calendar-integration.md) | 05 | M |
| 13 | [Agenda views](13-agenda-views.md) | 07, 12 | L |
| 14 | [Notifications](14-notifications.md) | 07 | M |
| 15 | [Settings](15-settings.md) | 11–14 | M |
| 16 | [Widgets & App Intents](16-widgets-intents.md) | 08, 14 | M |
| 17 | [Import / export](17-import-export.md) | 02, 04 | M |
| 18 | [Polish, accessibility & release](18-polish-release.md) | all | M |

03 and 04 are pure Swift and can run in parallel with 05–06.
12 can run in parallel with 06–11.

---

## Session protocol (every prompt includes this by reference)

1. Read `docs/PROJECT.md` and the repo `CLAUDE.md` before writing code.
2. Create a branch `mnicholson/<prompt-slug>` from `main`.
3. Before coding, briefly restate the plan and list any spec ambiguities. Ask only if one blocks you;
   otherwise pick the option most consistent with PROJECT.md and note it.
4. Keep pure logic in `Packages/DaylineKit` with Swift Testing tests. Inject `now`, `Calendar` and `TimeZone`.
5. Before finishing, all of these must pass:
   - `swift test --package-path Packages/DaylineKit`
   - `xcodebuild -scheme Dayline -destination 'platform=macOS' build`
   - `xcodebuild -scheme Dayline -destination 'platform=iOS Simulator,name=iPhone 17' build`
6. Launch the app (simulator and/or Mac) and verify the feature visually in light **and** dark mode.
7. If you changed a decision or the data model, update `docs/PROJECT.md` (decisions log + affected section).
8. Finish with a short summary: what shipped, what was deferred, any follow-ups. Then commit.
