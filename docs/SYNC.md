# iCloud sync (SwiftData + CloudKit)

Dayline mirrors its SwiftData store to the user's **private** CloudKit database (PROJECT.md D4, D28). This file is the
setup guide, the release checklist and the manual test script.

## Identifiers

`Config/Base.xcconfig` holds placeholders (`dev.dayline.*`). Each developer overrides them in the git-ignored
`Config/Local.xcconfig`:

```
DEVELOPMENT_TEAM = <team id>
DAYLINE_BUNDLE_ID = com.example.dayline.app
DAYLINE_APP_GROUP = group.com.example.dayline
DAYLINE_ICLOUD_CONTAINER = iCloud.com.example.dayline
```

- iCloud container IDs are **permanent**: they can't be deleted or renamed. Use a domain you own.
- The app reads the container from `DaylineICloudContainer` in Info.plist and passes it to SwiftData explicitly
  (`.private(id)`), so it never depends on entitlement order.
- `DAYLINE_CLOUDKIT_ENABLED` (Info.plist `DaylineCloudKitEnabled`) is `NO` in `NoSigning.xcconfig`. Unsigned builds
  then use a local store and never create a `CKContainer` (that traps without the entitlement).

## First run (Development environment)

1. Build signed: `xcodebuild -scheme Dayline -destination 'platform=macOS' -allowProvisioningUpdates build`.
   Automatic signing registers the App ID, app group, iCloud container and push capability on the team.
2. Push the schema to CloudKit **Development** once, and again after every model change:
   ```
   open -n <DerivedData>/Build/Products/Debug/Dayline.app --args -DaylineInitializeCloudKitSchema
   ```
   (DEBUG only: builds a throwaway `NSPersistentCloudKitContainer` from `CurrentSchema.models` and calls
   `initializeCloudKitSchema()`.) Check the log:
   `/usr/bin/log show --last 5m --info --predicate 'subsystem == "dev.dayline.Dayline"'` (in zsh, plain `log` is a
   shell builtin). A `badContainer` (CKError 5) right after the container is first created goes away on a retry.
3. In the CloudKit Console (icloud.developer.apple.com) → the container → Development → Schema, confirm the record
   types `CD_Folder`, `CD_TaskList` (with `CD_kind`), `CD_Tag`, `CD_TodoTask`, `CD_Subtask`, `CD_DismissedEvent`,
   `CD_Completion` exist.

## Deploy Schema to Production (before any TestFlight/App Store build)

- [ ] All model changes are additive (new optional/defaulted properties, new entities). No renames, no deletions, no
      type changes (§4.1). A schema change means a new `SchemaVn` + a migration stage.
- [ ] Re-ran `-DaylineInitializeCloudKitSchema` on the final model.
- [ ] CloudKit Console → Development → **Deploy Schema Changes…** → review the diff → Deploy to Production.
- [ ] `aps-environment` is `production` in the release entitlements (Xcode sets it when archiving).
- [ ] Smoke test a TestFlight build on two devices with a production iCloud account. Releasing: docs/RELEASING.md.

## What happens at runtime

- `CloudKitSyncBackend` folds `NSPersistentCloudKitContainer.eventChangedNotification` (setup/import/export) and
  `CKContainer.accountStatus` into `SyncStatus`: idle / syncing / error / noAccount / disabled, last import and export,
  last error. Shown in the sidebar footer and Settings → Sync & Privacy.
- After each successful import: `DedupeService` runs, the logical day refreshes, widgets reload and
  `.daylineRemoteChangesMerged` is posted (notifications reschedule in prompt 14). Dedupe also runs on launch.
- Preferences: `SyncedSettingsStore` writes synced keys to `NSUbiquitousKeyValueStore` and `UserDefaults`; external
  changes are copied into `UserDefaults` (PROJECT.md §5.12 lists synced vs device-local keys).
- Settings → Sync & Privacy → Sync With (device-local: iCloud, Dayline Server or Off) applies on the next launch;
  anything but iCloud opens the store local-only (D47).

## Manual test script

**Driving it without the UI (DEBUG):** `-DaylineProbe "add:X;rename:X=>Y;notes:Y=>text;tag:Y=>name;list:Trips=>item;delete:Y"`
runs those edits at launch, and logs every task, list and tag at launch and after each import
(`/usr/bin/log show --info --predicate 'subsystem == "dev.dayline.Dayline" AND category == "Probe"'`; the simulator's
log isn't readable this way, so check it in the UI). Simulator: `xcrun simctl launch booted <bundle id> -DaylineProbe "…"`.

Devices: the Mac app and the iPhone 17 simulator, both signed builds from the same commit, both signed into the same
iCloud account (Settings → Sign in in the simulator). Development environment. Allow a minute for each sync; the
simulator doesn't get push, so bring it to the foreground (or relaunch) to pull.

| # | Steps | Expected |
|---|-------|----------|
| 1 | Mac: create "Sync A" in the Inbox. | iPhone shows it; status "Synced just now" on both. |
| 2 | Both offline (Mac Wi-Fi off; simulator: Mac offline too, so run 2a then 2b). Mac: rename "Sync A" → "Mac edit". iPhone: create "Phone offline". Go online. | Both see "Mac edit" and "Phone offline". |
| 3 | Conflicting titles: Mac renames "Mac edit" → "Title M"; within a few seconds iPhone renames it → "Title P". | Both converge on whichever save reached CloudKit last (last-writer-wins). No duplicate task. |
| 4 | Delete vs edit: Mac deletes a task while the iPhone edits its notes. | Both devices agree. Order at CloudKit decides: if the edit is exported first, the Mac's import brings the task back with the edit; if the delete lands first, the edit is dropped. |
| 5 | Same tag offline on both: Mac offline creates tag `errands` on a task; iPhone creates tag `Errands` on another task. Both online. | After the next import, one `errands` tag remains (oldest UUID); both tasks carry it. |
| 6 | Same list offline on both: create list "Trips" on each while offline, add a task to each. Online. | One "Trips" with both tasks. |
| 7 | Sync off: iPhone Settings → Sync With → Off, relaunch. Status "Sync off"; new tasks stay local. Back to iCloud, relaunch. | Status returns to synced; local tasks made while off upload. |
| 8 | Preferences: change "day ends at" on the Mac (Settings, prompt 15). | iPhone picks it up after foregrounding. |

### Results

Record the date, commit, and pass/fail per row here after each run.

**2026-12-01, branch `mnicholson/icloud-sync`** (Mac app + iPhone 17 simulator, same iCloud account, Development
environment, both signed with `com.mattynick.dayline.app`; edits made with `-DaylineProbe`):

| # | Result | Notes |
|---|--------|-------|
| 1 | Pass | iPhone → Mac in ~2.5 min (first sync after schema init); later round trips took seconds. |
| 2 | Pass (online only) | Mac rename reached the iPhone on relaunch. Offline halves not run: the simulator shares the Mac's network, and turning the Mac offline also cuts the dev session. Needs a physical iPhone. |
| 3 | Pass | Simultaneous renames "Title M" (Mac) / "Title P" (iPhone) converged to "Title P" on both. No duplicate. |
| 4 | Pass | Concurrent delete (Mac) and notes edit (iPhone): the edit reached CloudKit first, so the task survived with the edit on both. |
| 5 | Pass | `errands` (Mac) and `Errands` (iPhone) created simultaneously: one `errands` tag on both devices, on both tasks. |
| 6 | Pass | "Trips" created on both: one list with both items on both devices. |
| 7 | Not run | Sync switch verified only on an unsigned build (status "iCloud sync off"). |
| 8 | Not confirmed | Mac wrote `dayEndsAtHour=6` (synced) and `notificationsEnabled=false` (device) through the probe; after ~1 min and `simctl icloud_sync` (which errors with BRCloudDocs 153) the simulator still showed 4:00 AM. iCloud key-value storage is unreliable in the Simulator; recheck on a physical iPhone. |

