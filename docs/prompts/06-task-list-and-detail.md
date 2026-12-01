# 06 — Task list rows & task detail (incl. subtasks, tags, Markdown notes)

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.2.

## Goal
Make tasks fully viewable and editable, except the date/repeat picker (prompt 07) and NL quick add (prompt 08).

## Do
1. **TaskRow:** circular checkbox with ring tinted by priority (none = secondary), title (strikethrough + fade on complete with a short animation, Reduce Motion aware), metadata line: date/time (red if overdue, accent if today), repeat glyph, list name+color (when not in that list), tag chips, subtask progress `2/5`, notes glyph.
2. Interactions: tap checkbox to complete (delegates to repository, so repeats advance). Swipe actions on iOS (complete, schedule quick menu, delete). Context menu on both: Today / Tomorrow / Next Week / No date, Priority submenu, Move to list, Tags, Duplicate, Delete. Drag-to-reorder within a list (manual sort). Multi-select + bulk actions on macOS and iPad (edit mode on iPhone).
3. Inline "new task" row at the bottom of each list (plain title for now; NL arrives in 08).
4. **TaskDetail:**
   - Title (multi-line), list picker, priority segmented control (None/Low/Med/High with distinct colors and symbols, colorblind-safe), tag token field (autocomplete, create new tag inline, emoji ok).
   - Date summary row that opens a stub picker (replaced in 07).
   - Subtasks: checklist with reorder, Return creates next, Backspace on an empty row deletes it, "complete all" action.
   - Notes: Markdown editor with Edit/Preview toggle. Render with `AttributedString(markdown:)` for inline styles, and support block-level lists/headings/code via a small renderer or a vetted SPM package (evaluate `swift-markdown-ui` or Apple `swift-markdown`; justify the choice). Links are tappable. Checkboxes in markdown (`- [ ]`) render but don't need to sync with subtasks.
   - Footer: created/updated timestamps, delete.
5. Settings-driven behavior (read from a `DaylineSettings` type; UI in 15): show/hide completed, auto-complete parent when all subtasks done (default off).

## Acceptance
- Every field round-trips through SwiftData and survives relaunch.
- Keyboard: ⌘N new, Space toggles complete on selected row (macOS), ⌘⌫ delete, Return edits.
- VoiceOver reads each row as one element with actions (complete, delete).
