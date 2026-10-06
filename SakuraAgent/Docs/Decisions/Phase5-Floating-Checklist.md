# Phase 5 Decisions: Floating Checklist Window with Hover Guidance

## Package verification (per the plan's own "Verify" requirements)

- **Floating panel:** no SPM package among this project's resolved dependencies provides a
  configurable, non-activating, all-Spaces `NSPanel`. `FloatingChecklistPanelController` is a thin
  hand-rolled wrapper instead, per the plan's own fallback. See `Docs/Decisions/Package-Choices.md`.
- **Global shortcut:** `KeyboardShortcuts` (sindresorhus, resolved at 3.1.0) is adopted, confirmed by
  reading the resolved package directly. `GlobalChecklistShortcut` wraps `KeyboardShortcuts.onKeyUp`;
  re-binding via `KeyboardShortcuts.Recorder` belongs in Settings (Phase 8).

## What's genuinely built vs. what still needs Phase 6/8

- **Guidance generation and the quick-ask responder are real, tested logic**, not stubs: both call
  Ollama (via the shared `OllamaOneShotChatClient`) through an injectable protocol, exactly like
  Phase 2's router. `StepGuidanceGenerator` caches per plan/step/language and falls back to the
  step's own title on any failure; `ChecklistQuickAskResponder` reuses Phase 4's
  `WixGuidanceSession.systemPrompt(language:activeStep:)` rather than building a second prompt.
  What's *not* built: anything deciding *when* to call these from a live window — that's Phase 8's
  "opens automatically when a plan is loaded."
- **"Open this page" and "Look this up"** are optional closures on `ChecklistItemHoverGuidanceView`
  (`onOpenPage`, `onLookThisUp`), `nil` until something can supply them. "Open this page" needs a
  live chat session proposing a URL (Phase 8); "Look this up" needs the web search that doesn't exist
  until Phase 6. Passing `nil` means the button simply doesn't render — no dead button shipped.
- **The floating window itself is real, working `NSPanel` configuration** — not a stand-in. Every
  AppKit property the plan calls for (`level`, `styleMask`, `hidesOnDeactivate`, `collectionBehavior`,
  frame autosave) is set and tested through `FloatingChecklistPanelController`. What's not wired yet
  is *when* it shows/hides automatically based on mode and active plan — Phase 8's job, and also why
  `GlobalChecklistShortcut.register` isn't called from anywhere yet (no app-level owner exists to call
  it at launch).
- **The known limitation** ("the app cannot see the browser page") isn't new code — it falls out
  naturally from `StepGuidanceGenerator`/`WixGuidanceSession` only ever knowing about plan steps, never
  the live page. Writing this into the actual user guide is Phase 9's listed item, not duplicated here.

## One `OllamaOneShotChatClient`, two thin adapters — Phase 2's router untouched

Guidance generation and quick-ask both need "send a system+user prompt to Ollama, get text back,"
differing only in whether a JSON schema is enforced and what temperature to use. Rather than each
duplicating the `URLSession`/`URLRequest` plumbing (or widening Phase 2's `RouterInferenceClient`
protocol to add a schema parameter, which would have meant touching already-shipped, tested Phase 2
code for a Phase 5 convenience), `OllamaOneShotChatClient` owns that plumbing once, and
`OllamaStepGuidanceInferenceClient`/`OllamaQuickAskInferenceClient` are thin adapters around it with
their own schema/temperature. `OllamaRouterInferenceClient` (Phase 2) is deliberately left as-is — a
future cleanup phase could unify all three, but that's not this phase's call to make unilaterally.

## Hover view model: delay and timing stay out of the testable state machine

`ChecklistItemHoverGuidanceViewModel` has no `Task.sleep` or timer inside it. `beginHover` just
records which item is pending; the view runs the actual ~0.4s delay with an async sleep (matching
Phase 3's `BilingualTitleFadeView` pattern) and then calls `completeHoverIfStillPending` — which only
reveals if hover hasn't moved to a different item or ended in the meantime. That split is what makes
"hover view model (delay, cancel, pin, dismiss)" — the plan's own Phase 5 test item, worded almost
exactly this way — testable without waiting on a real timer. `pin`/`dismiss` double as the
accessibility path: a tap, a keyboard activation, or a VoiceOver accessibility action all call `pin`
directly, bypassing hover entirely (plan: "provide click-to-pin, keyboard focus, and VoiceOver
equivalents").

## Splitting real-network clients into their own files, mid-phase

First draft bundled `OllamaStepGuidanceInferenceClient` in the same file as `StepGuidanceGenerator`
(mirroring how Phase 2 bundles `OllamaRouterInferenceClient` with `LocalModelRouter`), and likewise
for the quick-ask pair. That dragged `StepGuidanceGenerator.swift` to 82% and
`ChecklistQuickAskResponder.swift` to 62% coverage — not because the generator/responder logic itself
was undertested (both are fully covered via fakes), but because the untestable-without-network
concrete Ollama client shared the file and pulled the average down. Moved each concrete client into
its own file (no logic change) so the coverage number reflects what's actually tested: both
`StepGuidanceGenerator.swift` and `ChecklistQuickAskResponder.swift` read 100% now, and the three
Ollama network clients (new and Phase 2's) each read 0% on their own, honestly — a real, not
hidden, gap. `OllamaRouterInferenceClient` wasn't moved out of `LocalModelRouter.swift` to match,
since that's Phase 2 code and the fix doesn't need to touch it to be correct here.

## Touched-file coverage

Logic: `FloatingChecklistPanelController.swift`, `FloatingChecklistWindowPreferencesStore.swift`,
`ChecklistItemHoverGuidanceViewModel.swift`, `ChecklistGuidanceCacheStore.swift`,
`StepGuidanceGenerator.swift`, `ChecklistQuickAskResponder.swift` are all 100%.
`WebsitePlanProgressController.swift` is 92%. All clear 90%.

Not covered by unit tests, each for a reason already documented for earlier phases:
`OllamaOneShotChatClient.swift`, `OllamaStepGuidanceInferenceClient.swift`,
`OllamaQuickAskInferenceClient.swift` (real network calls, same as `OllamaRouterInferenceClient`);
`GlobalChecklistShortcut.swift` (not called from anywhere yet — no app-level owner exists to register
it at launch); `FloatingChecklistContentView.swift`, `ChecklistItemHoverGuidanceView.swift`,
`ChecklistResponseAreaView.swift` (not hosted in the running app yet, same reason
`SplashScreenView`'s sibling views and Phase 4's views read low — see
`Docs/Decisions/Phase3-Language-And-Localization.md`). 166 tests passing total.
