# 01 — Bootstrap the Dayline repo and Xcode project

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` first, especially §3 Architecture.

## Goal
Create a building, empty-but-real multiplatform app with the package layout every later session depends on.

## Do
1. **Project generation:** add `project.yml` for XcodeGen. Generate `Dayline.xcodeproj` with:
   - `Dayline` multiplatform app target (iOS 26 / macOS 26), bundle id `dev.dayline.Dayline` (placeholder, configurable via an xcconfig).
   - Capabilities wired but not yet used: iCloud (CloudKit, container `iCloud.dev.dayline.Dayline`), Push Notifications (remote-notification background mode on iOS), App Groups (`group.dev.dayline`).
   - `DaylineWidgets` extension target (empty placeholder widget) sharing the app group.
   - Swift 6 language mode, strict concurrency complete.
   - Signing team read from a git-ignored `Local.xcconfig` (provide `Local.xcconfig.example`).
2. **Local package** `Packages/DaylineKit` with targets: `DaylineModels`, `DaylineCore`, `DaylineRecurrence`, `DaylineParsing`, `DaylineImport`, and test targets for each. Use Swift Testing. Each target gets one trivial passing test.
3. **App shell placeholder:** `NavigationSplitView` showing "Dayline" so both platforms launch.
4. **Repo hygiene:** `LICENSE` (MIT), `README.md` (pitch, screenshots placeholder, build instructions, link to PROJECT.md), `.gitignore` (Xcode, SwiftPM, `Local.xcconfig`, `*.xcodeproj` *if* you decide to not commit it — decide and document; recommended: commit `project.yml` only and gitignore the generated project), `.swift-format` or SwiftLint config (pick one, document it).
5. **CLAUDE.md** at repo root: how to generate the project, build/test commands from the protocol, architecture rules from PROJECT.md §3 and §4.1 (summarized, linking back), "never call `Date()` in package logic".
6. **CI:** `.github/workflows/ci.yml` on macOS runner: install XcodeGen, `swift test` for the package, build both platforms. No signing.
7. Default branch is `main`. Make the initial commit there; later prompts branch from it.

## Acceptance
- Fresh clone → `xcodegen && open Dayline.xcodeproj` → runs on Mac and iPhone simulator.
- `swift test --package-path Packages/DaylineKit` green.
- CI workflow is syntactically valid (`actionlint` if available).
