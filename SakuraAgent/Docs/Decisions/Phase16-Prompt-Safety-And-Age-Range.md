# Phase 16: Prompt Safety Checking and Declared Age Range — Decisions

## What this is

A safety check for free text that ends up injected into a system prompt (the Settings "Additional Rules" per mode, and the pre-existing global "System prompt addition"), judging both malicious/jailbreak intent and age-appropriateness, plus a debounced advisory warning while typing a chat message. Backed by the person's declared age range, requested once through the real system permission sheet.

## No existing package does this; cloud moderation APIs were rejected outright

There is no Swift/macOS package that checks text for "malicious intent + age-appropriateness" with downloadable definitions. The realistic alternatives were a downloaded wordlist/blocklist (weak against paraphrased jailbreak attempts, bad at judging nuance, prone to false positives on legitimate homework content) or a cloud moderation API (OpenAI Moderation, Google Perspective). The latter was rejected without building a prototype: `ChatRuntimeCoordinator`'s own comments already record an explicit "Ollama-only, no cloud backends" decision (`Docs/Decisions/Phase8-Main-UI-Integration.md`), and sending a student's chat text to a new third-party service would both reverse that decision and raise its own privacy question. Per `AGENTS.md`'s "Adding a different backend/provider... needs its own planning-doc entry and explicit sign-off" rule, that was never on the table here.

## `PromptSafetyChecker`: on-device FoundationModels first, local Ollama fallback

`FoundationModelsPromptSafetyBackend` uses Apple's on-device `SystemLanguageModel` via `LanguageModelSession` and `@Generable` guided generation (not free-form JSON parsing — a stronger well-formedness guarantee than every Ollama-backed classifier in this app uses). `SystemLanguageModel.Guardrails` violations are caught as an automatic "unsafe" verdict, layered under the explicit structured judgment. When Apple Intelligence isn't available (`SystemLanguageModel.default.availability != .available`), `OllamaPromptSafetyBackend` takes over — same local model, same JSON-schema `format` convention as every other classifier in this codebase. Neither call ever leaves the device.

One correction made while implementing: an engineer-drafted prompt specifying this feature referred to a `SystemLanguageModelSession` type and claimed FoundationModels' guardrail errors without verifying the real API surface. `DocumentationSearch` against the actual FoundationModels docs confirmed the session type is `LanguageModelSession` (`SystemLanguageModel` is the model, not the session) and confirmed `LanguageModelError.guardrailViolation`/`.refusal` do exist as described. Built against the verified shape, not the drafted one.

## Declared Age Range: real system permission, not a Settings field

Rather than invent a Settings-based age field, `DeclaredAgeRangeProvider` uses Apple's real Declared Age Range API (`requestAgeRange` environment action, `AgeRangeService`) — a system-presented permission sheet, with Family Sharing parental controls already built in upstream. Requested once per launch (the system itself caches the response), feeding `PromptSafetyChecker`; declined or unavailable falls back to judging conservatively rather than skipping the age dimension.

**Known cost:** the `com.apple.developer.declared-age-range` entitlement requires development code signing (a Team ID in Signing & Capabilities), which this project didn't previously need. This broke every build until a team was selected — flagged to the author directly rather than worked around silently.

**Update (Phase 17):** the author doesn't have an Apple Developer account, so configuring signing wasn't an option after all. The entitlement was removed and the actual `requestAgeRange` call disabled (commented out, not deleted) — `ageRangeDescription` now always resolves to `nil`. A manually-set `BrowsingLevel` (see `BrowsingLevelStore`, Phase 17) stands in for it in the meantime, exposed as a Settings slider that greys out the moment a real declared age range becomes available again. See `Docs/Decisions/Phase17-Custom-Assistant-Modes.md` for the full resolution.

## Hard gate vs. advisory — the ceiling is ManifoldKit's own API surface

Per-mode "Additional Rules" and the global "System prompt addition" are hard-gated: `PromptSafetyChecker` runs on every save, a rejected or unverifiable ("couldn't check — is Ollama running?") result never persists. The global addition previously auto-saved on every keystroke with no check at all; it now requires an explicit Save that goes through the same gate.

Chat messages are different. Multiple existing decisions in this codebase (`EnsembleVerifier`'s doc comment, `HomeworkAnswerPatternDetector`, `MathNotationDetector`) already record that ManifoldKit's `ChatView` has no pre-send hook — detection during typing can only ever suggest, never intercept Send, because ManifoldKit owns that button. The chat-message safety check is therefore a debounced advisory banner (`MainChatWindowView.promptSafetyBanner`), the same shape as the existing math/trigger banners, not a block. This is disclosed as a limitation, not presented as a guarantee it isn't.

## What's tested vs. what isn't, and why

**No automated test suite was written for this phase** — `PromptSafetyChecker`, both backends, `DeclaredAgeRangeProvider`, and the Settings gating logic were only verified via `XcodeRefreshCodeIssuesInFile` (compiles clean) and manual reasoning, not `Testing`/XCTest. This does not meet the 90%-coverage coding standard. Before this phase is done: add tests for `OllamaPromptSafetyBackend` (behind a fake `PromptSafetyInferenceClient`, same shape as every other Ollama-backed feature's tests), and for the Settings save-gate logic's three outcomes (safe/rejected/unverifiable). `FoundationModelsPromptSafetyBackend` itself is hard to unit test directly (it calls the real on-device model with no injectable seam) — follow `AssistantModeDetector`'s own precedent of a narrow protocol seam if this needs to be driven by fakes later.
