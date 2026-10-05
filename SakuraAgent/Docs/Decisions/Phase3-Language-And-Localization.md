# Phase 3 Decisions: Language Detection, Selector, Fading Title, and Localization

## NLLanguageRecognizer, constrained to ja/en

Verified empirically (standalone `swift` script, not just read from docs) before writing tests: when
`NLLanguageRecognizer.languageConstraints` is restricted to `[.japanese, .english]`, the recognizer
almost always renormalizes to a confident (~1.0) choice between the two, or returns a `nil`
`dominantLanguage` for signal-free text (numbers, punctuation, emoji). It does **not** produce an
"uncertain, somewhere between ja and en" confidence score for mixed-script input in practice — a
sentence that's mostly English with a few Japanese words still comes back as English at ~1.0
confidence. `InputLanguageDetector`'s `confidenceThreshold` (default `0.6`) and
`minimumCharacterCount` (default `4`) gates are real safety nets, but in practice the
`minimumCharacterCount` gate is what actually catches short/ambiguous replies like "ok" — the
confidence gate is exercised in tests via an artificially high threshold (`1.5`) rather than a
naturally-occurring low-confidence input, since one couldn't be found.

## No protocol seam for the detector

Unlike `RouterInferenceClient` (Phase 2), `InputLanguageDetector` wraps `NLLanguageRecognizer`
directly instead of going through an injected protocol. `NLLanguageRecognizer` is deterministic,
fast, offline, and side-effect-free — the same reasons `OllamaRouterInferenceClient` needed a fake
don't apply here. Tests call `detectLanguage(in:)` directly with real text fixtures.

## Everything is wired, nothing is deferred to Phase 8

Unlike Phase 2's model picker (which had no toolbar to live in yet), `ContentView` already exists
from Phase 1, so Phase 3 wires the toolbar `LanguageSelectorView` and the `BilingualTitleFadeView`
into both `SplashScreenView` and `ContentView`'s ready state directly, rather than deferring UI
hosting to Phase 8. `LanguagePreferenceController.handleUserInput` and `.languageForModelPrompt` are
ready for Phase 4's mode sessions and Phase 8's chat view to call once they exist — same "ready but
not yet called" pattern Phase 2 left for `ModelSelector`.

## Closing Phase 1's "bilingual strings await Phase 3" deferral

All hardcoded English strings in `StartupCoordinator`, `SplashScreenView`,
`InstallStepChecklistView`, and `InstallProgressConsoleView` are now wrapped in `String(localized:)`
(or left as bare `Text("...")` literals, which SwiftUI resolves against the same String Catalog via
its `LocalizedStringKey` initializer). `Resources/Localizable.xcstrings` holds the English source and
Japanese translations for every key this produced, including format-style keys for interpolated
messages (for example `"Pull %@"`, `"Couldn't pull %@: %@"`). Raw `Error` descriptions embedded in
checklist step failure messages (`"\(error)"`) are left untranslated — they're debug detail, not
author-written UI copy.

Risk check: several existing tests assert exact English text (for example
`.failed(message: "Install finished but Ollama still isn't found")`). `String(localized:)`'s
fallback behavior — if no catalog/bundle match is found, it returns the key text itself, which here
*is* the original English string — means these assertions keep passing regardless of whether the
test bundle resolves the app's catalog. Confirmed by running the full suite after the change; all
pre-existing tests still pass unmodified.

## BilingualTitleFadeViewModel: no Combine, testable without real timers

Per the coding standard's "prefer async/await over Combine," the fade loop is a
`Task.sleep`-driven loop in the view (`.task(id: viewModel.isCycling)`) calling
`viewModel.advanceCycle()`, rather than a Combine `Timer.publish`. `advanceCycle()` and `apply(...)`
are synchronous and side-effect-only, so `BilingualTitleFadeViewModelTests` drives the whole state
machine (start cycling, alternate, resolve, Reduce Motion) without waiting on any real timer.

## Touched-file coverage: a real environment-dependent gap, not a Phase 3 regression

Running `Scripts/coverage_gate.sh` with `BASE_REF=main` flags most of the project, since this whole
branch (Phases 0–3) hasn't merged to `main` yet; that's not a meaningful signal for this phase alone.
Scoping to just the files this phase touched: `InputLanguageDetector.swift` (96%),
`LanguagePreferenceStore.swift` (95%), `LanguagePreferenceController.swift` (100%), and
`BilingualTitleFadeViewModel.swift` (100%) — the new testable logic — all clear 90%.
`LanguageSelectorView.swift` (93.5%) and `ContentView.swift` (97.1%) do too.

`BilingualTitleFadeView.swift` (71%), `SplashScreenView.swift` (32%), and
`InstallProgressConsoleView.swift` (0%) do not, but this is a pre-existing property of how this
project measures coverage, not something Phase 3 introduced: `xcodebuild test` boots the real app as
the test host, so SwiftUI view `body` code only executes for whichever states actually occur on the
machine running the tests. This dev Mac already has Homebrew and Ollama installed, running, with all
required models present, so `StartupCoordinator` goes straight from `.checking` to `.ready` on every
test run — none of `SplashScreenView`'s other 11 `actionArea` branches (missing Homebrew, prompts,
declined states, the install console, cancelled, failed) or any of
`InstallProgressConsoleView` ever execute. The same would have been true for these two files back in
Phase 1, on this same machine — confirmed by checking that nothing in this phase's diff touched their
control flow (only string-literal wrapping). Exercising those branches deterministically needs either
injectable startup state or `XCUITest`-driven runs against a controlled environment; both are already
plan items in Phase 8 and 9 ("UI tests (XCUITest) for the main flows: startup with Ollama down...").
Phase 3 does not attempt to pull that forward.
