# Phase 1: Concurrency Bugs Found While Building the Startup Flow

**Date:** 2026-10-04

Two real bugs surfaced while writing `ProcessRunner`/`StartupCoordinator` and their tests — not environment flakiness, both confirmed and fixed.

## This project defaults every type to `@MainActor`

`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` is set on the `SakuraAgent` target (Xcode's "approachable concurrency" default). Any type or protocol without explicit isolation is implicitly `@MainActor`-isolated. This is desirable for `@Observable` UI state (`StartupCoordinator`, `InstallStepChecklist`) but broke plain `actor` conformance: `actor FoundationProcessRunner: ProcessRunner` failed with "actor cannot conform to global-actor-isolated protocol" because `ProcessRunner` had silently become `@MainActor`-isolated, and an `actor` is isolated to itself, not to `MainActor`.

**Fix:** marked `ProcessRunner` and every plain-data/service type it touches (`ProcessOutputLine`, `OllamaModelListing`, `OllamaHealthStatus`, `RequiredModelManifest`, `AllowlistedCommand`, `HomebrewServiceLauncher`, `UpdateChecker`, etc.) `nonisolated` explicitly. Left `StartupCoordinator` and `InstallStepChecklist` on the implicit `@MainActor` default, since they're genuinely UI-bound.

**How to apply:** any new plain value type or protocol meant to be used from a background `actor` or freely across concurrency domains needs an explicit `nonisolated` — don't rely on the project default, which is `@MainActor`, not the usual `nonisolated`.

## A fire-and-forget `Task` inside an actor races the caller — and masked itself as a hard crash in tests

`FakeProcessRunner`/`ScriptedProcessRunner` were originally `actor`s that recorded each invocation via `Task { await self.recordInvocation(...) }` inside `run()`, a method called synchronously (not awaited) by the caller. A test would then immediately do `await processRunner.invocations`. Both the fire-and-forget `Task` and the test's read are independently-scheduled hops onto the same actor — nothing guarantees the recording hop is enqueued before the read. This produced intermittent, nondeterministic crashes in the Swift Testing runner (`_applyScopingTraits`), which looked at first like environment/sandbox instability but reproduced with and without coverage, parallel execution, and the harness's own sandboxing — a genuine data-ordering bug, not a flake.

**Fix:** rewrote both fakes as plain `final class ... : @unchecked Sendable` using an `NSLock` to protect the invocations array, recorded synchronously inside `run()` before the method returns. No actor hop, no race, and tests can read `.invocations` without `await`.

**How to apply:** don't use a detached/fire-and-forget `Task` inside an actor to record something a caller will read moments later without awaiting that same `Task`. Either make the recording call itself awaited by the caller, or avoid the actor hop entirely (a lock-protected class, as here) when the state is simple and the isolation guarantees of an actor aren't actually needed.

## A cancelled `AsyncStream` can end "successfully" if you only check cancellation inside the loop body

`StartupCoordinator`'s install/start/pull methods did `for await line in stream { try Task.checkCancellation(); ... }`. When a stream never yields another element and is torn down by the *consuming* `Task` being cancelled (rather than the producer calling `continuation.finish()`), the `for await` loop simply ends — no element is produced, so the `Task.checkCancellation()` inside the loop body never runs, and the code falls through to the success path as if the command had completed normally. Caught by a test (`cancellingAnInFlightPullLeavesTheStepCancelled`) that used a `FakeProcessRunner` configured to hang until cancelled: the coordinator ended up `.ready` instead of `.cancelled`.

**Fix:** added `try Task.checkCancellation()` immediately *after* each `for await` loop too, inside the same `do` block, so a loop that ended due to cancellation (rather than genuine completion) is still caught before the success path runs.

**How to apply:** whenever cancellation is inferred from "the loop ended without throwing," check `Task.checkCancellation()` right after the loop exits, not only inside the loop body — a loop can end silently on cancellation without ever re-entering its body.
