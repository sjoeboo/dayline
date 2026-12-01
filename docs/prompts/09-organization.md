# 09 — Folders, lists, tags: management, emoji & color coding

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.8, D7.

## Goal
Full CRUD and arrangement of the organization layer, with a consistent color system.

## Do
1. **Color system:** `DaylinePalette` with ~12 curated named colors (dynamic light/dark variants that meet WCAG AA as text tint on row backgrounds) plus custom color (`ColorPicker`). Store as hex with an optional palette key so palette tweaks propagate. Add a unit test that checks contrast ratios.
2. **Create/edit sheets** for Folder, List, Tag: name (emoji welcome; if the name starts with an emoji, offer "use as icon"), color, list icon (SF Symbol picker with search, or emoji), folder assignment for lists.
3. **Sidebar management:** drag lists between folders and reorder folders/lists/tags (fractional `sortOrder`). Collapse state persisted per folder. Context menus: rename, color, duplicate list, archive list, delete (with confirmation summarizing what gets deleted/moved).
4. **Tag view:** all tasks with a tag across lists; tag chips everywhere use the tag color.
5. **Archived lists** section (collapsed) with restore.
6. **Name normalization helper** (`trim`, case-fold, Unicode NFC) used for matching `#list`/`@tag` in the parser and for dedupe in prompt 10. Emoji must survive normalization.

## Acceptance
- Create "🏠 Home" (green) inside "📁 Personal". It shows correctly in the sidebar, rows, quick-add autocomplete and the parser (`#Home` and `#🏠 Home` both resolve; document the rule).
- Reorder persists across relaunch. Delete flows match PROJECT.md delete rules.
