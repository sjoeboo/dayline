# 02 — SwiftData model (CloudKit-ready)

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §4 carefully. Its rules are non-negotiable.

## Goal
Implement the persistent model in `DaylineModels` and a thin write layer in `DaylineCore`, CloudKit-compatible from day one.

## Do
1. `SchemaV1: VersionedSchema` with `Folder`, `TaskList`, `Tag`, `TodoTask`, `Subtask`, `DismissedEvent` exactly per §4.2. Add a `DaylineMigrationPlan` (one stage for now).
   - All properties optional or defaulted; all relationships optional with inverses; no `.unique`.
   - `TodoTask.recurrence` is `Data?` holding a Codable value. Expose a computed `recurrenceRule` accessor. The type itself lands in prompt 03, so for now define a `RecurrenceRule` placeholder protocol or leave a `Data` passthrough. Keep it compiling.
   - `reminderOffsets` must be CloudKit-safe. Prefer encoding to `Data` over relying on array transformable behavior. Document why.
   - Delete rules: List→tasks cascade, Task→subtasks cascade, Folder→lists nullify.
2. `LocalDay` value type (`yyyy-MM-dd` string ⇄ `DateComponents`/`Date` with an injected Calendar) and helpers for `dueMinute`. Include a `LogicalDay` helper that applies `dayEndsAtHour`.
3. `ModelContainerFactory` in `DaylineCore`: production (app-group URL, `cloudKitDatabase: .automatic`), in-memory for tests and previews, and `.none` for a "local only" debug flag.
4. `TaskRepository` / `OrganizationRepository` (`@MainActor`): create, update, move, reorder (fractional `sortOrder`), complete/uncomplete, delete. Stamp `updatedAt` on every write. Completing a repeating task should call a `RecurrenceAdvancing` protocol (no-op stub until prompt 03).
5. Query helpers / `FetchDescriptor` builders: inbox, list, tag, today (incl. overdue), upcoming(14 days), completed.
6. `PreviewData` seeding (folders with emoji names, colored lists, tags, tasks with subtasks/priorities/dates) for SwiftUI previews.
7. Tests (in-memory container): CRUD, cascade/nullify behavior, ordering inserts between items, today/overdue with rollover hour across midnight and DST transitions.

## Acceptance
- Schema passes a CloudKit-compatibility test you write: reflect over the schema and assert there are no unique attributes, no non-optional relationships, and every attribute is optional or defaulted.
- All tests green. The app builds; nothing visible changes yet.
