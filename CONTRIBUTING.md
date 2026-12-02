# Contributing to Dayline

Thanks for helping. Dayline is a small, opinionated app, so please open an issue to talk about anything bigger than
a bug fix before writing code.

## Setup

```bash
brew install xcodegen
xcodegen generate          # Dayline.xcodeproj is generated and git-ignored
open Dayline.xcodeproj
```

Signing is optional for development: `-xcconfig Config/NoSigning.xcconfig` builds without a team (no iCloud, no
widgets data sharing). To sign, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in your team
and identifiers. See [docs/SYNC.md](docs/SYNC.md) for iCloud.

## Before you open a pull request

```bash
swift test --package-path Packages/DaylineKit
swift format lint --strict --recursive App Widgets Shared Share UITests Packages/DaylineKit/Sources Packages/DaylineKit/Tests
xcodebuild -scheme Dayline -destination 'platform=macOS' -xcconfig Config/NoSigning.xcconfig build
xcodebuild -scheme Dayline -destination 'platform=iOS Simulator,name=iPhone 17' -xcconfig Config/NoSigning.xcconfig build
```

CI runs the same checks.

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
