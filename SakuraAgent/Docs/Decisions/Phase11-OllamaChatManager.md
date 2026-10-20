# Phase 11 Decision: `OllamaChatManager` — Built, Not Wired In

Phase 11 was added at the author's explicit request as a standalone two-step routing chat
manager — a fast model classifies intent with `keep_alive: 0`, a larger model answers with
`keep_alive: "5m"`, talking to Ollama's HTTP API directly with no ManifoldKit dependency. The
plan flagged this needed a decision before building: does it replace, sit alongside, or feed into
Phase 2's `LocalModelRouter` and Phase 8's `ChatRuntimeCoordinator`, which already handle this
app's real routing and residency?

## Decision: built exactly as specified; not wired into the shipped app's chat path

`OllamaChatManager` is a real, fully tested, standalone `actor` at
`Contents/Features/OllamaChatManager/` — it exists exactly as asked, with no logic removed or
simplified from the plan's checklist. It is **not** called anywhere from `ChatRuntimeCoordinator`,
`MainChatWindowView`, or any other part of the live app.

**Why not wired in — it would be a strict regression to swap it in as the app's real chat path:**
`LocalModelRouter` + `ChatRuntimeCoordinator` + ManifoldKit's `ChatView`/`ConversationRuntime`
together already provide catalog-driven model selection (confirmed at 100% real-router accuracy
in Phase 9, after a prompt fix), manual override, web search tool-calling, conversation
persistence, Markdown rendering, homework guardrails, and the floating-checklist integration.
`OllamaChatManager` as specified is a bare two-step classify-then-answer HTTP pipeline with a
*fixed* three-word taxonomy (`CODING`/`GENERAL`/`CREATIVE`) — none of the above. Routing the real
app's chat through it would mean losing all of that capability for a narrower, less accurate
classifier, with no offsetting benefit. "Sits alongside" (built, present in the codebase, never
called) was judged better than silently replacing a working, evaluated system with a toy one, or
secretly wiring both in parallel and letting them drift — exactly the "two independently-evolving
routing paths" risk the plan called out.

**Why it was still worth building, not skipped:** it was a direct, explicit request with concrete
acceptance criteria (a named actor, specific `keep_alive` values, streaming support, a defined test
list) — not a vague "something like this." It stands on its own as a genuinely useful, small,
dependency-free utility (no ManifoldKit needed) for any future standalone use (a CLI tool, a
different lightweight surface) separate from this app's main chat experience.

## The one real idea from it that *did* make it into the shipped app

Building `OllamaChatManager` made explicit something Phase 9's performance investigation had
already found implicitly: Ollama's `keep_alive` default is not something to leave unstated.
`OllamaRouterInferenceClient.classify()` — the real client behind the *actual* shipped router —
sent no `keep_alive` field at all before this phase, relying on whatever the server's own default
happened to be (confirmed in Phase 9 to behave as immediate-eviction on this install, though
Ollama's documented default elsewhere is 5 minutes). That's a real, previously-unfixed gap. Added
an explicit `"keep_alive": 0` to that one request body — the router call has no reason to keep its
model resident, and this makes the intent correct regardless of the server's configured default,
closing the exact double-cold-load risk Phase 9 documented. This is the one concrete way Phase 11's
work fed back into the live app, short of wiring in the whole manager.

## Implementation notes

- `OllamaChatManager.swift` depends only on an injected `OllamaHTTPTransport` protocol — the real
  `URLSessionOllamaHTTPTransport` implementation lives in its own file
  (`OllamaHTTPTransport.swift`), deliberately left untested, matching every other real Ollama
  network client in this codebase (the lesson from Phase 5, applied from the start here rather
  than retrofitted as it was for `LocalModelRouter.swift` in Phase 9).
- The routing step fails open to `.general` on any failure (request error, non-2xx, bad JSON, or
  an unrecognized classification word) — mirrors `LocalModelRouter`'s "never blocks an answer"
  rule. The answer step does not fail open; its errors surface as typed `OllamaChatManagerError`
  cases, since there's nothing left to fall back to once the answer call itself fails.
- Tests (`OllamaChatManagerTests.swift`, via `FakeOllamaHTTPTransport`) cover intent parsing
  (exact word, case-insensitive, whitespace, garbage-falls-back-to-general), routing-table lookup
  including the fallback path, exact request-body assertions for both `keep_alive` shapes (`0` vs
  `"5m"`), a multi-chunk streaming decode, a non-streaming decode, and both typed-error paths —
  entirely via the injected transport seam, no real network calls.
