# 08 — Quick add with live natural-language highlighting

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.4.

## Goal
Capture a task in one line: `make coffee 6am tomorrow #Home @☕ !2` → fully configured task.

## Do
1. `QuickAddField`: a text field that re-parses on every change (debounce ≤ 50 ms) via `DaylineParsing`. Recognized tokens are highlighted inline (date/time = accent, list = list color, tag = tag color, priority = priority color) using `AttributedString` in a `TextEditor`/`TextField` (macOS 26 / iOS 26 support attributed text editing; fall back to an overlay technique if needed and document it).
2. Below the field: chips summarizing the parse ("Tomorrow 6:00 AM", "Home", "☕", "Medium"). Tapping a chip or highlighted token **un-applies** it (re-parse with that token disabled, so the text stays in the title). A small "x" clears it.
3. Autocomplete popover when typing `#` or `@`: fuzzy-matched existing lists/tags with color + emoji. Unknown `#list` → "Create list ‘X’" option.
4. Context defaults: adding inside a list defaults the list. Adding in Today defaults to today. Adding in a tag view pre-applies that tag. Parsed values override context.
5. Entry points: inline new-task row in every list (replace prompt 06's plain row), ⌘N sheet/popover on macOS, "+" on iOS presenting a compact sheet with the keyboard up. Return = add and keep the field open for the next task. ⌘Return/shift-Return = add and open the detail.
6. Undo: after adding, show a brief toast with Undo (uses `UndoManager`).

## Acceptance
- Every example in PROJECT.md §5.4 typed into the UI produces the right task.
- Typing stays smooth with 10k tasks in the store (lists/tags lookup cached).
- UI test: type "make coffee 6am tomorrow", press Return, and assert the task exists with the correct due day/minute.
