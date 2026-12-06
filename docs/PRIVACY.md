# Privacy

Dayline has no analytics, no ads and no third-party SDKs, and the developer runs no server. The developer receives
nothing.

- **Your tasks** live on your devices and, depending on Settings → Sync & Privacy → Sync With:
  - **iCloud:** in your private iCloud database. Apple holds that data under your Apple Account; with Advanced Data
    Protection it's end-to-end encrypted.
  - **Dayline Server:** on a server that you, or someone you trust, runs. Its operator can read the data. What it
    stores is in [SELF_HOSTING.md](SELF_HOSTING.md#whats-stored).
  - **Off:** on that device only.
- **Synced settings** go the same way: iCloud key-value storage, or the Dayline Server account.
- **Assistants (MCP)** see your tasks only if a server's administrator turns this on and you create a token for one.
  Revoking the token cuts it off.
- **Calendars** are read on the device with your permission and never copied anywhere. Dismissing an event stores
  only its identifier and day.
- **Notifications** are scheduled locally on each device.
- **Exports** are files you choose to save and share.

## App Store privacy answers

| Question | Answer |
|---|---|
| Do you or your third-party partners collect data from this app? | **No, we do not collect data from this app.** |
| Tracking | No tracking; `NSPrivacyTracking` is false and there are no tracking domains. |

"Collect" means transmitting data off the device in a way that the developer or partners can access. iCloud data
stored in the user's own private database isn't collected by the developer, per Apple's definitions, and neither is
data sent to a Dayline Server the user chooses, which the developer doesn't run.

## Required-reason APIs (`PrivacyInfo.xcprivacy`)

| API | Reason | Why |
|---|---|---|
| `UserDefaults` | CA92.1 | The app's own preferences. |
| `UserDefaults` | 1C8F.1 | The app group shared by the app and its widget. |

Both the app (`App/PrivacyInfo.xcprivacy`) and the widget extension (`Widgets/PrivacyInfo.xcprivacy`) ship a manifest.
Update them if a new required-reason API is used (file timestamps, disk space, system boot time, active keyboards).
