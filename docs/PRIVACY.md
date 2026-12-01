# Privacy

Dayline has no server, no analytics, no ads and no third-party SDKs. The developer receives nothing.

- **Your tasks** live on your devices and, if iCloud sync is on, in your private iCloud database. Apple holds that
  data under your Apple Account; with Advanced Data Protection it's end-to-end encrypted.
- **Synced settings** use iCloud key-value storage under your account.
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
stored in the user's own private database isn't collected by the developer, per Apple's definitions.

## Required-reason APIs (`PrivacyInfo.xcprivacy`)

| API | Reason | Why |
|---|---|---|
| `UserDefaults` | CA92.1 | The app's own preferences. |
| `UserDefaults` | 1C8F.1 | The app group shared by the app and its widget. |

Both the app (`App/PrivacyInfo.xcprivacy`) and the widget extension (`Widgets/PrivacyInfo.xcprivacy`) ship a manifest.
Update them if a new required-reason API is used (file timestamps, disk space, system boot time, active keyboards).
