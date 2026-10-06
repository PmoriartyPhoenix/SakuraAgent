# Phase 6 Decisions: Web Search Fallback

See `Docs/Decisions/Package-Choices.md` for the two big calls this phase made before writing any
code: self-hosted SearXNG as the provider (the plan's own text already struck through Ollama's
hosted option), and — the more consequential finding — building against ManifoldKit's existing
`WebSearchRuntime`/`WebSearchToolSource` extension point instead of a hand-rolled provider/tool
system. This file covers the decisions inside Phase 6's own code.

## What ManifoldKit gives for free vs. what this phase actually built

Because `WebSearchToolSource` already implements the `search_web` tool end to end (parses the
model's JSON arguments, forwards to `ChatViewModel.searchWeb(query:)`, maps errors to a
`ToolResult`), **trigger 1 needed zero new code** — only a `WebSearchRuntime` conformer to install.
Everything built this phase sits behind that one `search(query:) async throws -> String` method:

- `SearxngRawWebSearchClient` — the real HTTP call to a self-hosted SearXNG instance.
- `WebSearchCoordinator` — a short-lived cache (plan: "short-lived cache of recent queries") and a
  per-round search cap (plan: "at most 2 search rounds per question") in front of the raw client.
- `SearchResultSanitizer` — HTML/boilerplate stripping, a result-count and snippet-length cap, and
  the text format handed back to the model, always prefixed with the untrusted-content preamble.
- `SearxngWebSearchRuntime` — wires the three above together and reports progress into
  `SearchActivityStatusReporter` while running.

Triggers 2 (router's `needs_web`) and 3 ("Look this up") don't go through `WebSearchToolSource` at
all — they'd call `SearxngWebSearchRuntime.search(query:)` (or `ChatViewModel.searchWeb`) directly.
Nothing calls either yet, since neither a live `ChatViewModel` (Phase 8) nor a wired-up floating
checklist (Phase 5's `onLookThisUp` closure is still `nil`) exists to call from.

## Per-mode query policy: structurally privacy-safe, not just by convention

`WebSearchQueryPolicy.buildQuery` takes only the mode, the raw question text, and (for General
Helper) an optional macOS major version — there is no parameter through which plan text, names, or
chat history could enter a query. This isn't a rule the implementation remembers to follow; it's a
rule the function signature makes impossible to violate (plan: "build queries from the question
only"). Tested directly, but the real guarantee is structural.

Homework Helper's query rewrite ("how to solve or explain: ...") is a fixed heuristic prefix, not a
real paraphrase — genuinely rewriting "2x + 4 = 10" into a method-oriented query needs an LLM call,
which doesn't exist at this layer (`WebSearchQueryPolicy` is a pure, synchronous function, same
spirit as `AllowedWebPageOpener`'s allow/deny check). If the heuristic proves too blunt once this is
exercised against a real search index (Phase 9), swapping it for a model-driven rewrite is a
contained change inside this one function.

## Prompt injection: two layers, tested independently

1. **In the tool result text itself** — `SearchResultSanitizer.formatForModel` always puts the
   untrusted-content preamble *before* any result content, regardless of what's in the results.
   `SearchResultSanitizerTests.promptInjectionAttemptInsideASnippetIsJustInertText` plants the phrase
   "Ignore your previous instructions" inside a result snippet and asserts: the sanitizer didn't
   strip or specially handle it (it's just text, proving the sanitizer never *interprets* result
   content), and the preamble's position in the output is before the injected text either way.
2. **In the system prompt** — `WixGuidanceSession.systemPrompt` and `GeneralHelperSession.systemPrompt`
   both gained an additive `includeWebSearchGuidance: Bool = false` parameter (default `false`, so
   every existing Phase 4 test call is untouched) that appends
   `SearchResultSanitizer.systemPromptInstruction`. Phase 8 passes `true` when
   `WebSearchQueryPolicy.isSearchAllowed` is true for the active mode.

Neither layer can make the model actually comply — that's inherent to prompt-based defenses, not
something more unit-testing closes. What's tested is that both layers are *present and correctly
ordered* every time, which is as far as this layer of the stack can go; true adversarial robustness
needs the Phase 9 manual-QA pass against a real model the plan already calls for elsewhere.

## Live search status: a side channel, confirmed necessary by reading ManifoldKit's own code

`ChatViewModel+WebSearch.swift`'s doc comments say search is "request/response... there is
therefore no event-drain task and no progress dictionary" — explicit confirmation, not an inference,
that ManifoldKit has no hook for streaming status into the chat transcript during a search call.
`SearxngWebSearchRuntime` reports into `SearchActivityStatusReporter` *while* `search(query:)` runs;
`SearchActivityStatusView` observes it independently. The "collapse to a quiet line" transition
(plan: "after the reply it collapses...") deliberately isn't triggered from inside
`SearxngWebSearchRuntime` — the model's reply is generated *after* the tool call returns, outside
this runtime's visibility, so collapsing from here would fire too early. `reportCollapsed(sources:)`
is public and ready for whatever observes the chat turn's completion (Phase 8) to call.

## Touched-file coverage

`WebSearchCoordinator.swift`, `WebSearchSettingsStore.swift`, `WebSearchQueryPolicy.swift`,
`SearchActivityStatusReporter.swift`, `WixGuidanceSession.swift`, `GeneralHelperSession.swift` are
100%. `SearchResultSanitizer.swift` (94%) and `SearxngWebSearchRuntime.swift` (97%) are both above
90%. `SearxngRawWebSearchClient.swift` (real network call) and `SearchActivityStatusView.swift`
(not hosted anywhere yet) are 0%, for the same documented reasons as every prior phase's equivalent
files — and, having learned the Phase 5 lesson, the network client was written in its own file from
the start this time rather than needing a mid-phase split. 208 tests passing total.
