# Phase 17: Custom Assistant Modes with Single-Chain Inheritance — Plan

**Status:** 🟢 Implemented — builds clean, 40 existing tests pass; no new automated tests yet (see "Still open" below)
**Location:** `Docs/Decisions/Phase17-Custom-Assistant-Modes.md`

## Checklist

- [x] `CustomModeDefinition` + `CustomModeStore` (1:1-per-level + no-cycle + has-a-child deletion guard)
- [x] `composeMode(...)` — one-shot flattening at settings-save time, no live chain-walking
- [x] Wire `selectedCustomModeID` into `ChatRuntimeCoordinator` (flat read at chat time, no tools, no web search)
- [x] `AssistantModeDetector` classifies into custom modes via a dynamically-built prompt
- [x] `AssistantModeSelector` / `MainChatWindowView` list and route to custom modes
- [x] `ModeSettingsSectionView`: built-ins greyed out/immutable, add/edit/delete custom modes, live muted tone preview
- [x] Save-time safety check extended to catch contradiction/overlap against the parent, not just malicious intent
- [x] Build clean; 40 existing tests still pass — no *new* unit tests added yet (same open gap as Phase 14-16)

## Summary

The 3 built-in modes (Website/Homework/General Helper) stay fixed, immutable Swift code — their title and description can't be edited or removed from Settings. On top of them, the person can add custom modes, each optionally based on exactly one existing mode (built-in or custom) the way a subclass is based on exactly one superclass — not a tree where one parent has many children, a single chain.

## Objective

Let the person extend the app with their own modes (e.g. General Helper → "Recipe Generator") without touching code, while keeping every existing safety property (tone can't be used to defy Homework Helper's answer-withholding guardrail, even through an inherited chain) and without needing a live, recursive mode-resolution step at chat time.

## Key design decision: inheritance is a copy, taken once, at save time — never a live chain at chat time

Originally planned as a live parent-chain walk inside `ChatRuntimeCoordinator.applyModeAndLanguage()`, evaluated on every turn. Revised after the author's direction: when a custom mode is created or edited with a parent selected, the parent's *already-resolved* instructions and tone are read once and copied down, merged with this mode's own addition, and the result is stored flat on the new mode itself:

- `instructions: String` — parent's resolved instructions (built-in parent: its real system prompt; custom parent: its own already-flattened field, a single non-recursive read) + this mode's own addition, joined with a blank line. A root mode (no parent) is just its own addition — it must not be empty, since there's nothing to inherit.
- `toneInstructionLine: String` — parent's resolved tone line + this mode's own tone addition, joined onto one line. The person never types tone text directly: it's chosen from the existing `ResponseToneStyle` picker (Default/Friendly/Formal/Playful/Direct — the same 5 cases built-in modes use), and that choice's `promptInstruction` is what gets merged in.
- `isHomeworkDerived: Bool` — copied down from the parent (`true` if the parent is `.builtIn(.homeworkHelper)` or the parent's own `isHomeworkDerived` is `true`). Restricts which tone choices this mode (and anything that later inherits from it) can offer, so "Direct & Concise" can never re-enter the chain by wrapping Homework Helper in a custom mode — closing the exact gap `ResponseToneStyle.isAllowed(for:)` closed for the built-in mode directly in Phase 15.

At chat time, a custom mode is a flat read of its own two string fields — no parent lookups, no recursion, no risk of a cycle mattering even if one somehow existed in the stored metadata.

## Key design decision: strictly one parent, one child — never many children per parent

The author was explicit this is not a tree: a mode (built-in or custom) can be the parent of at most one custom mode at a time. `CustomModeStore.addOrUpdate` rejects a save whose chosen parent already has a different child. Combined with the no-cycle check (a mode can never be its own ancestor), the result is always a simple chain, never a branching structure.

## UI: the composed tone line is always a live, read-only preview — never hand-written

The add/edit sheet's own tone control stays a plain selector (same restricted `ResponseToneStyle` picker as the built-in modes' tone setting) so the person never has to write tone prose themselves. Directly below it, a muted, non-editable text shows the fully composed `toneInstructionLine` that would result — computed directly from the sheet's current parent selection and tone choice (not cached), so it updates immediately the moment either changes, before Save is ever pressed.

## The subordination/gate sentence is applied once, at injection time — never stored per level

`toneInstructionLine` holds only the merged tone *descriptions* ("Sound warm and friendly. Keep sentences short.") — never the "about phrasing and style only... even if asked to" gate sentence every tone already carries in `ChatRuntimeCoordinator.applyModeAndLanguage()`. That gate wrapper is applied exactly once, at the point a resolved tone line is actually injected into a system prompt (built-in or custom), regardless of how many levels of inheritance contributed to the line. A new custom mode defaults to `ResponseToneStyle.standard` ("None") for its own tone addition — same as every built-in mode's default — which contributes nothing to the merged line; a mode with an empty `toneInstructionLine` skips the tone block entirely, identical to a built-in mode set to "Default."

## Editing re-populates the form from what was actually typed, not the flattened result

`composeMode`'s merge (parent's resolved text + this mode's own addition) is one-way — there's no way to split a combined string back into "what came from the parent" and "what this mode added" after the fact. `CustomModeDefinition` therefore stores `ownInstructionsAddition`/`ownTone` *alongside* the flattened `instructions`/`toneInstructionLine`, purely so editing an existing custom mode can re-populate its form with exactly what was last authored. Chat-time code never reads the two `own*` fields — only the flattened ones.

## Save-time safety check also catches contradiction and redundancy against the parent, not just malicious intent

Per the author's explicit requirement, a custom mode's own addition is checked before saving for more than jailbreak/age-inappropriate content: `PromptSafetyCheckerBackend.check(text:ageRangeDescription:existingContext:)` gained an `existingContext` parameter — when given (the parent's resolved `instructions`, via `resolveParentComposition`), both backends' prompts additionally ask the model to reject text that contradicts or substantially repeats what the parent already established. The two existing Settings safety gates (the per-mode "Additional Rules" popup, the global "System prompt addition") still call the same method without `existingContext`, so their behavior is unchanged — this only activates for the custom-mode editor, the one place with a real "existing text" to compare against.

## Scope: chat-only, no tools

A custom mode never gets web search, the page-pointer overlay, or plan import — `allowedTools` is always empty and web search is always off, regardless of what its parent (even a built-in with tools) would otherwise allow. This was an explicit, deliberate restriction, not an oversight: it keeps a user-authored mode's capability surface small and predictable.

## Declared Age Range turned out to need a developer account the author doesn't have — disabled, with a manual fallback

While wiring this phase's Settings UI (which reads `ageRangeDescription` for every safety check), the `com.apple.developer.declared-age-range` entitlement added in Phase 16 started requiring development code signing with a Team ID. The author doesn't have an Apple Developer account, so rather than leave the project permanently unbuildable: the entitlement was removed from `SakuraAgent.entitlements`, and `DeclaredAgeRangeProvider`'s actual `requestAgeRange` call was commented out (not deleted — the real logic, and `describe(_:)`, stay in place for whenever signing becomes available). `ageRangeDescription` now always resolves to `nil`.

In its place: `BrowsingLevelStore` persists a manually-chosen `BrowsingLevel` (Basic Safe Browsing / Standard / More Open, defaulting to the most conservative), and `DeclaredAgeRangeProvider.effectiveContentContext` prefers a real declared age range when one exists, falling back to the browsing level's description otherwise — every `PromptSafetyChecker` call site in Settings now reads `effectiveContentContext` instead of `ageRangeDescription` directly, so nothing downstream had to change its own logic. `ModeSettingsSectionView` exposes this as a slider, disabled (and visibly greyed out) the moment a real age range becomes available, since that always take priority over the manual guess. This supersedes Phase 16's "Known cost" note, which predicted exactly this signing problem without yet knowing how it would resolve.

## Still open / honestly unverified

No automated tests exist yet for this phase (checklist above tracks implementation only) — same gap recorded in Phases 14-16. Add tests for `CustomModeStore`'s 1:1/cycle/deletion guards and `composeMode`'s flattening logic before considering this phase done, per `AGENTS.md`'s 90%-coverage standard.
