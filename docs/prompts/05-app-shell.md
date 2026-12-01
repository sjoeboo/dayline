# 05 — App shell & navigation

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §1 principles and §5.1.

## Goal
The navigational skeleton on both platforms, wired to real SwiftData queries, feeling native.

## Do
1. Inject the production `ModelContainer` (from `ModelContainerFactory`) at the app root. Previews use the in-memory container plus `PreviewData`.
2. **macOS:** `NavigationSplitView` with sidebar (Smart lists → Folders (disclosure groups) → Lists → Tags), content column = task list, detail column = task detail placeholder. Toolbar: New Task (⌘N), view options, search (`.searchable`). Standard window/menus (`CommandGroup` for New Task, Find).
3. **iOS/iPadOS:** same `NavigationSplitView` (collapses on iPhone into a stack). Root list mirrors the sidebar with counts. Floating "+" button / bottom-bar add on iPhone.
4. Smart lists: Inbox, Today (overdue section + today), Upcoming (grouped by day, 14 days), All, Completed. Each shows a count badge where appropriate. Folder/list/tag rows show color dot or icon/emoji.
5. App-wide `AppState` (`@Observable`): selection, search text, logical-today ticker that updates at the rollover hour and on `significantTimeChangeNotification`.
6. Theme: respect system appearance now. Add the Settings plumbing for System/Light/Dark via `preferredColorScheme` (UI for it lands in prompt 15), plus accent color.
7. Empty states using `ContentUnavailableView`.
8. Deep-link scheme `dayline://list/<uuid>`, `dayline://task/<uuid>`, `dayline://today` (used later by widgets).

## Acceptance
- With PreviewData seeded via a debug menu item ("Seed sample data", DEBUG only), you can navigate every smart list, folder, list and tag on Mac and iPhone/iPad simulators, in light and dark.
- No business logic in views beyond query selection.
