# 17 — Import (Todoist, TickTick) & JSON export

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.11 and §9.

## Goal
Get data in from the apps people are leaving, and always be able to get everything out.

## Do
1. **Dayline JSON v1** (`DaylineImport`): a versioned, documented schema (`docs/EXPORT_FORMAT.md`) covering folders, lists, tags, tasks (floating dates, recurrence rule JSON), subtasks, dismissed events and synced settings. Use stable UUIDs. This is the future sync wire format (§9), so be deliberate.
2. Export: full JSON via `fileExporter` (both platforms), filename `Dayline-Export-YYYY-MM-DD.json`. Optionally Markdown export per list (nice-to-have).
3. Import pipeline: `Importer` protocol → `ImportPlan` (pure value: entities to create, mapping, warnings) → preview UI (counts, warnings, target folder "Imported from Todoist") → `apply(plan)` in a single batch with undo-by-deleting-the-import-folder.
   - **Dayline JSON:** round-trip exact. Merge by UUID (skip or overwrite existing, user choice).
   - **Todoist:** CSV template/export format (TYPE, CONTENT, DESCRIPTION, PRIORITY (invert: Todoist p1=4 → High), INDENT for subtasks, DATE natural-language strings parsed via `DaylineParsing`, labels via `@` in content). Projects become lists.
   - **TickTick:** CSV backup (Folder Name, List Name, Title, Content, Tags, Priority, Status, Due Date, Repeat (RRULE), Is Check list, …). Map RRULE → `RecurrenceRule` where supported, else warn and keep a note in the description.
   - Document which fields are dropped. Obtain format samples from official docs/help center, and keep small anonymized fixtures in `Tests/Fixtures`.
4. Tests: fixture-based import tests for each format, a round-trip export→import equality test, and malformed-file error messages.

## Acceptance
- Importing each fixture shows a correct preview and creates the expected structure. Export → wipe → import restores identical data (by UUID and field values).
