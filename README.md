# Dayline

A calm, native task manager for iPhone, iPad and Mac, in the spirit of TickTick, Todoist and Things.
Fast natural-language capture ("pay rent every month on the 1st #Home !3"), repeating tasks, an agenda
that shows your calendar next to your tasks, and private iCloud sync. Single-user, open source (MIT).

> **Status:** 1.0. See the spec in [docs/PROJECT.md](docs/PROJECT.md), how it's built in
> [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), what's next in [docs/ROADMAP.md](docs/ROADMAP.md), and what changed
> in [CHANGELOG.md](CHANGELOG.md).

## Screenshots

<p>
  <img src="docs/images/iphone-today.png" width="260" alt="Today on iPhone, light">
  <img src="docs/images/iphone-today-dark.png" width="260" alt="Today on iPhone, dark">
</p>

## Privacy

No accounts, no analytics, nothing sent to the developer. Your data stays on your devices and in your own iCloud.
Details: [docs/PRIVACY.md](docs/PRIVACY.md).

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

With a free Apple ID (Personal Team), see the comments at the bottom of `Local.xcconfig.example`: it runs on your
own devices without iCloud sync, push or the shared widget store.

With no team at all, build with `Config/NoSigning.xcconfig` (ad-hoc signing, no entitlements). That runs on the Mac
and in the simulator:

```bash
xcodebuild -scheme Dayline -destination 'platform=macOS' -xcconfig Config/NoSigning.xcconfig build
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

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
