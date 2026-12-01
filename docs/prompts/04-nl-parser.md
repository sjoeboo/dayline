# 04 — Natural-language quick-add parser

Follow the session protocol in `docs/prompts/README.md`. Read `docs/PROJECT.md` §5.4 (examples table = minimum test set) and §5.5.

## Goal
`DaylineParsing`: turn `"make coffee 6am tomorrow"` into a structured `ParsedTask` with exact token ranges for UI highlighting.

## Design constraints
- Pure Swift, deterministic, inject `now: Date`, `calendar`, `timeZone`, `weekStart`. English only.
- Our own tokenizer + grammar first. `NSDataDetector` (or a vetted chrono port, evaluated in this session) is a **fallback** for free-form dates only. Document the choice and benchmark it.
- Output: `ParsedTask { title, dueDay?, dueMinute?, durationMinutes?, recurrence: RecurrenceRule?, listName?, tagNames, priority?, tokens: [ParsedToken(range: Range<String.Index>, kind, displayText)] }`.
- Title = input with recognized token ranges removed, whitespace collapsed. Never eat words that are part of the title when ambiguous ("Monday meeting notes" with no other date cue → treat "Monday" as the date but keep it if `disabledKinds` says so. See UI un-apply below).
- `parse(_:, disabled: Set<TokenID>)` lets the UI re-parse with specific interpretations turned off (the tap-to-un-apply behavior).

## Grammar to cover
- **Relative:** today, tonight (→ 19:00 default, configurable), tomorrow, tmr/tmrw, yesterday (reject), next week/month, in N days/weeks/months, this weekend, next <weekday>, <weekday>.
- **Absolute:** dec 12, 12 dec, 12/12 (locale-aware M/D vs D/M from injected locale), 2026-12-12, "the 1st".
- **Times:** 6am, 6:30pm, 18:00, noon, midnight, morning (09:00), afternoon (15:00), evening (19:00); "at" optional.
- **Durations:** for 15m / for 1h / for 1.5 hours / 9-10am (range → start + duration).
- **Recurrence:** every day/weekday/weekend, every mon, wed, fri, every other week, every 2 weeks on tue, every month on the 1st/15th/last day, every 2nd tuesday, every year, every dec 12, daily/weekly/monthly/yearly. Recurrence implies a first dueDay = first occurrence ≥ today.
- **Tokens:** `#list` / `#"multi word"`, `@tag` (Unicode/emoji safe, terminate at whitespace), `!1` `!2` `!3` and `p1`/`p2`/`p3` (p1 = high).
- Ignore tokens inside backticks or quotes so users can escape: `` buy `#2 pencils` ``.

## Do
1. Tokenizer → candidate matchers (each returns ranges + semantic value) → conflict resolver (longest match wins, recurrence beats plain date, last explicit date wins with a warning).
2. 120+ table-driven tests. Include every row of PROJECT.md §5.4, emoji titles/tags, punctuation, mixed case, multiple dates, escaping, and a fixed `now` near a year boundary and a DST change.
3. Microbenchmark test: 200-char input parses in < 5 ms (release build) on Apple silicon.

## Acceptance
- All examples in §5.4 pass. Tokens' ranges map exactly to the source substrings.
- No SwiftData import in this module.
