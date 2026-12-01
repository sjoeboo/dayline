# 10 — iCloud sync hardening (SwiftData + CloudKit)

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` D4, D5, D16, §4.1, §8.

## Goal
Sync works reliably between Mac and iPhone, failures are visible, and the known CloudKit pitfalls are handled.

## Do
1. Verify the production container uses the iCloud container + app group. Confirm the CloudKit schema initializes in the Development environment (document the `initializeCloudKitSchema` / first-run steps and the "Deploy Schema to Production" checklist in `docs/SYNC.md`).
2. **Sync status:** observe `NSPersistentCloudKitContainer.eventChangedNotification` (reachable via the underlying store notifications) and `CKContainer.accountStatus`. Expose a `SyncMonitor` (`@Observable`): state (idle/syncing/error/noAccount), last successful import/export date, last error (human-readable). Show a subtle indicator in the sidebar footer and in Settings → Sync.
3. **Remote change handling:** refresh derived state (today counts, notifications reschedule hook, widgets reload) when remote changes merge.
4. **Dedupe pass** (`DedupeService` in DaylineCore): after remote changes and on launch, merge Tags and Lists with the same normalized name (prompt 09 helper) and the same parent folder. Keep the oldest `createdAt`, re-point relationships, delete the duplicates. Also dedupe `DismissedEvent` by (externalID, occurrenceDay). Fully unit-tested with an in-memory container.
5. **Synced preferences:** `SyncedSettingsStore` wrapping `NSUbiquitousKeyValueStore` with a UserDefaults fallback, observing external changes. Define which settings are synced vs device-local (write the list into PROJECT.md §5.12).
6. **Escape hatches:** Settings → Sync & Privacy: "iCloud sync" toggle (requires relaunch; switches container to `.none`), and an ADP explainer paragraph with a link to Apple's Advanced Data Protection support page.
7. **Manual test script** in `docs/SYNC.md`: two devices, offline edits on both, conflicting title edits (last-writer-wins expected), delete-vs-edit, create same tag offline on both → dedupe.

## Acceptance
- Run the manual script on Mac + iPhone simulator (signed into the same sandbox iCloud account) and record results in the session summary.
- Dedupe tests green. No duplicate Inbox can exist by construction (it's virtual).
