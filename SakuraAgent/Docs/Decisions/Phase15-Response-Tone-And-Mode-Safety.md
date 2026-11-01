# Phase 15: Voice/Tone Setting and Mode-Routing Safety — Decisions

## What this is

A per-mode "voice/tone" setting (Default, Friendly & Encouraging, Formal & Professional, Playful & Lighthearted, Direct & Concise), plus two routing-safety fixes found while building it: Auto mode wasn't reliably catching homework questions, and the resolved mode under Auto was invisible to the user.

## Tone is layered on top of a mode's own prompt, never a replacement for it — and one tone is structurally blocked for Homework Helper

`ResponseToneStyle.promptInstruction` describes *how* to sound, never *what* to say or skip; `ChatRuntimeCoordinator.applyModeAndLanguage()` appends it after the mode's own system prompt with an explicit subordination clause ("about phrasing and style only... never means stating a final answer directly... even if asked to"). That wording alone was judged insufficient for one case: "Direct & Concise" reads close enough to "just give me the answer" that a student could pick it specifically to pressure Homework Helper into skipping the teaching step. `ResponseToneStyle.isAllowed(for:)` makes this a structural restriction, not just a wording one — Homework Helper's tone picker never offers that option at all, and `ResponseToneSettingsStore.tone(for:)` re-validates on read so a stale persisted value can't slip through either. (Phase 17 extends this restriction to inherit down custom-mode chains — see that phase's doc.)

## Auto mode was silently skipping short homework questions

`AssistantModeDetector.detectMode` skips classification entirely for input at or under `shortInputCharacterThreshold` (8 characters) and falls back to whatever mode is already active — a deliberate "not worth a round trip" optimization for things like "hi". The gap: a bare equation ("5x=10", "2+2=?") is exactly this short, so it was falling through to whatever mode was already active (e.g. General Helper, which has none of Homework Helper's answer-withholding guardrail) without ever being classified. Fixed with a conservative, deterministic `looksLikeBareMathExpression` check (digit + math operator, every character restricted to a safe set) that routes straight to Homework Helper *before* the length gate — same "heuristic, not a parser, false negatives are safe" shape as `HomeworkAnswerPatternDetector`. Verified with a runtime check and locked in with `AssistantModeDetectorTests.bareEquationRoutesToHomeworkHelperWithoutClassifying` / `ordinaryShortInputIsUnaffectedByTheBareEquationCheck`.

## Where the Auto-resolved mode indicator lives

First tried as a small label next to the toolbar's mode picker, then moved to a dedicated row at the bottom-right of the chat window (`MainChatWindowView.autoModeResolvedModeRow`) after the author flagged the toolbar as already crowded. Shown only while Auto is on; reads `coordinator.selectedMode`/`isAutoModeEnabled` directly rather than duplicating state.

## What's tested vs. what isn't, and why

`AssistantModeDetector`'s bare-equation fix has real unit test coverage (see above). The tone feature itself (`ResponseToneStyle`, `ResponseToneSettingsStore`, the Settings picker, the system-prompt injection) has **no automated test suite** — verified only via `RunCodeSnippet` during development. This falls short of the 90%-coverage coding standard; add tests for `ResponseToneStyle.isAllowed`, `ResponseToneSettingsStore` per-mode isolation, and `ChatRuntimeCoordinator.applyModeAndLanguage()`'s tone-injection branch before considering this phase done.
