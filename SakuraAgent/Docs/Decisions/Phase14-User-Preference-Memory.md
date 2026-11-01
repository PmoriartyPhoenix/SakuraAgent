# Phase 14: User Preference Memory — Decisions

## What this is

A per-user learning memory: the app watches each completed exchange for durable facts about the person (background, goals, how they like things explained — never the current problem's specifics) and folds them into the system prompt for every future turn, in every mode and in the Ensemble checker. A toolbar button and standalone window let the person see, add, edit, and delete what's been learned directly.

## SwiftData instead of raw SQLite

`DictionaryIndex.swift` already documents that SQLite was tried and rejected for this project: it needs `libsqlite3.tbd` manually linked into the Xcode target, a step that can't be done by writing Swift code alone. Rather than hit that same wall again, `UserPreferenceMemoryStore` uses SwiftData (`UserPreferenceMemory` model), which is itself SQLite-backed under the hood, stored at `<Application Support>/SakuraAgent/UserMemory/store.sqlite` — a real per-user SQLite file, satisfying "contained within the app" and "per-user `~/Library`," with zero linking friction.

## Keeping the memory from growing exponentially or contradicting itself

Three layers, since the author was explicit that unbounded or self-contradicting growth was the main risk:

1. **Normalized-key upsert.** Every fact is written under a lowercase, slugified key (`UserPreferenceMemoryStore.normalize`); re-learning the same fact overwrites that row instead of creating a near-duplicate. The extraction prompt is also shown the existing key list and told to reuse one when updating something already known.
2. **Hard cap.** `maximumStoredPreferences = 200`; inserting past the cap evicts the least-recently-updated rows first.
3. **Daily consolidation pass.** `UserPreferenceMemoryMaintainer` runs once per launch (throttled to 24h, skipped below 8 entries) as a non-blocking splash-screen step, asking a model to merge duplicates, resolve contradictions, and prune to at most 40 entries. A malformed or empty reply is never applied — the store is left untouched rather than risking a wipe.

## Same context reaches every model in the pipeline, deterministically

The author asked whether a router LLM should filter which learnings reach each model, or whether models should fetch memory themselves. Neither: the cached preferences block is computed once per turn and handed, unchanged, to both the primary answering model (`viewModel.systemPrompt`) and the Ensemble checker model (threaded through `AnswerVerificationPostGenerationTask` → `EnsembleVerifier` → `EnsembleReplyReviewer`'s user prompt). A second LLM call to decide "what's relevant" would risk the checker and the answerer disagreeing about what's known about the user — the one thing this had to not do. Deterministic string injection can't drift that way, costs nothing extra, and is in the same style as the kanji-grade-level and reply-language instructions already appended the same way.

## What's tested vs. what isn't, and why

Verified by hand during development with live runtime snippets (`RunCodeSnippet`) against the real store/extractor/maintainer logic — confirmed per-mode isolation, key normalization/collision collapsing, and the cap/eviction path this way. **No automated `Testing`/XCTest suite was written for this feature** — it does not meet this project's own 90%-coverage coding standard. This is a known gap, not a silent one: before this feature should be considered done per `AGENTS.md`'s coding standards, add unit tests for `UserPreferenceMemoryStore` (upsert/evict/replaceAll), `UserPreferenceExtractor`/`UserPreferenceMemoryMaintainer` (behind fake inference clients, same shape as `AssistantModeDetectorTests`), and `UserPreferenceMemoryWindowView`'s draft/save logic.
