# Contributing to Dayline

Thanks for helping. Dayline is a small, opinionated app, so please open an issue to talk about anything bigger than
a bug fix before writing code.

## Building from source

Requirements: **Xcode 27** or later (iOS 27 / macOS 27 SDKs, which App Store Connect requires from April 2027; the
apps still run on iOS and macOS 26) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate          # Dayline.xcodeproj is generated and git-ignored
open Dayline.xcodeproj
```

Run `xcodegen generate` again whenever `project.yml` changes or you add or remove files.

### Signing

With no team at all, build with `Config/NoSigning.xcconfig` (ad-hoc signing, no entitlements, no CloudKit, no shared
widget store). It runs on the Mac and in the simulator:

```bash
xcodebuild -scheme Dayline -destination 'platform=macOS' -xcconfig Config/NoSigning.xcconfig build
```

To run on a device or use iCloud, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored) and
set your `DEVELOPMENT_TEAM`. If you don't own the `dev.dayline.*` identifiers, override the bundle ID, app group and
iCloud container there too. With a free Apple ID (Personal Team), see the notes at the bottom of that file: the app
runs on your own devices, without iCloud sync or the shared widget store. iCloud setup and the sync test script are
in [docs/SYNC.md](docs/SYNC.md).

For a populated, throwaway store in the simulator, launch a Debug build with `-DaylineInMemory -DaylineSeedSampleData`.

## Before you open a pull request

```bash
swift test --package-path Packages/DaylineKit
swift test --package-path Server
swift format lint --strict --recursive App Widgets Shared Share UITests Packages/DaylineKit/Sources \
  Packages/DaylineKit/Tests Server/Sources Server/Tests
xcodebuild -scheme Dayline -destination 'platform=macOS' -xcconfig Config/NoSigning.xcconfig build
xcodebuild test -scheme Dayline -destination 'platform=iOS Simulator,name=iPhone 17' -xcconfig Config/NoSigning.xcconfig
```

CI runs the same checks (the server tests on Linux too). Formatting uses
[swift-format](https://github.com/swiftlang/swift-format), which ships with the toolchain (config in `.swift-format`).

## How the code is organised

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and the product spec, [docs/PROJECT.md](docs/PROJECT.md). The rules
that matter most:

- Logic goes in `Packages/DaylineKit` with tests (Swift Testing). Views stay thin.
- Package code never reads the clock or the current calendar; inject `now`, `Calendar` and `TimeZone`.
- The data model must stay CloudKit-compatible (PROJECT.md §4.1); `CloudKitCompatibilityTests` enforces it. Schema
  changes are additive, through a new `VersionedSchema`.
- The export format is a contract: change `docs/EXPORT_FORMAT.md` with it, additively.
- If you change a decision or the data model, update PROJECT.md in the same pull request.

## Style

`swift format` with the repo's configuration. Comments explain *why*. User-facing text is short and plain, in
sentence case.

## Docs

- [docs/USER_GUIDE.md](docs/USER_GUIDE.md): every feature, for people using the app
- [docs/PROJECT.md](docs/PROJECT.md): the product spec and the decision log
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how it's put together
- [docs/SYNC.md](docs/SYNC.md): iCloud setup and testing
- [docs/SELF_HOSTING.md](docs/SELF_HOSTING.md): running Dayline Server
- [docs/PRIVACY.md](docs/PRIVACY.md): what's stored where
- [docs/RELEASING.md](docs/RELEASING.md): TestFlight, the App Store and the server image
- [docs/EXPORT_FORMAT.md](docs/EXPORT_FORMAT.md): the JSON export format
- [docs/ROADMAP.md](docs/ROADMAP.md): what's next
