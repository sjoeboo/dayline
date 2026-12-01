# Dayline

A calm, native task manager for iPhone, iPad and Mac, in the spirit of TickTick, Todoist and Things.
Fast natural-language capture ("pay rent every month on the 1st #Home !3"), repeating tasks, an agenda
that shows your calendar next to your tasks, and private iCloud sync. Single-user, open source (MIT).

> **Status:** early development. See the full spec in [docs/PROJECT.md](docs/PROJECT.md) and the
> implementation roadmap in [docs/prompts/](docs/prompts/README.md).

## Screenshots

_Coming soon._

## Requirements

- Xcode 26 or later (iOS 26 / macOS 26 SDKs)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Building

The Xcode project is **generated** from `project.yml` and is not committed.

```bash
xcodegen generate
open Dayline.xcodeproj
```

Re-run `xcodegen generate` whenever `project.yml` changes or you add or remove source files.

### Signing

To run on a device, or to use iCloud, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (it's
git-ignored) and set your `DEVELOPMENT_TEAM`. If you don't own the `dev.dayline.*` identifiers, override the
bundle id, app group and iCloud container there too.

Builds with no signing work as-is:

```bash
xcodebuild -scheme Dayline -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

### Tests

All headless logic lives in the local Swift package `Packages/DaylineKit`:

```bash
swift test --package-path Packages/DaylineKit
```

### Formatting

The repo uses [swift-format](https://github.com/swiftlang/swift-format), which ships with the Swift
toolchain. Its config is in `.swift-format`.

```bash
swift format --in-place --recursive App Widgets Packages/DaylineKit
swift format lint --strict --recursive App Widgets Packages/DaylineKit/Sources Packages/DaylineKit/Tests
```

## License

[MIT](LICENSE)
