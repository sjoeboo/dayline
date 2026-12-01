# 18 — Polish, accessibility, performance & v1 release prep

Follow the session protocol in `docs/prompts/README.md`. Read all of `docs/PROJECT.md` and compare it against the app.

## Goal
Close the gap between "works" and "feels native and finished."

## Do
1. **Spec audit:** walk every section of PROJECT.md §5 and produce `docs/V1_AUDIT.md` with a checkbox per requirement: ✅ done / ⚠️ partial / ❌ missing. Fix the small gaps. List the larger ones as follow-ups.
2. **Accessibility:** VoiceOver pass on every screen (rotor actions on rows, agenda items labeled with time + type), Dynamic Type up to AX5 without clipping, Reduce Motion/Transparency, Increase Contrast variants for the palette, full keyboard navigation on macOS. Use the Accessibility Inspector audit and fix findings.
3. **Performance:** seed 10k tasks / 300 lists via a DEBUG action. Profile scrolling, quick-add parsing, agenda week rendering and launch time with Instruments. Fix hot spots (fetch limits, `@Query` predicates, cached formatters).
4. **Visual polish:** consistent spacing scale, SF Symbols weights, empty states, app icon (light/dark/tinted variants; placeholder art acceptable), launch experience, onboarding (3 short cards: quick-add syntax, rollover, calendars; skippable, shown once).
5. **Mac niceties:** menu bar commands complete and with shortcuts, window restoration, multiple windows support for lists, Services/Share extension (stretch).
6. **Release prep:** privacy manifest (`PrivacyInfo.xcprivacy`), App Store privacy answers documented (no data collected by developer), version 1.0 build settings, a `CHANGELOG.md`, README screenshots, CONTRIBUTING.md, issue templates, `docs/ARCHITECTURE.md` (diagram of package targets and data flow).
7. **M2 backlog:** write `docs/ROADMAP.md` from PROJECT.md §7 plus audit follow-ups, each as a ready-to-paste prompt stub in this same format.

## Acceptance
- Audit file has no ❌ in M1 scope (or each one is explicitly deferred with a reason).
- TestFlight-ready archive builds for iOS and macOS (signing aside).
