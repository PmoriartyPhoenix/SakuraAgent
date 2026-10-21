# Phase 12 Decisions: Ensemble Answer Verification

Ensemble adds an independent second-model check after every assistant turn, deterministic Python
math instead of either model's own arithmetic, and a conditional "Check my answer" popup wired to
the previously-unwired `HomeworkAnswerChecker`. Two real constraints, found while building rather
than assumed up front, shaped the whole design — both are worth recording so a future session
doesn't rediscover them the hard way.

## ManifoldKit streams live; there is no pre-display hook

`ChatViewModel.sendMessage()` drains `conversationRuntime.events` and calls
`appendStreamingDelta(delta:to:)` on every `.tokenEmitted` event — the text is on screen as it
streams, before the turn even finishes (confirmed by reading `ChatGenerationCoordinator.swift`
directly). The only lifecycle hook ManifoldKit exposes is `PostGenerationTask.run(message:session:)`,
explicitly documented as firing "after the stream closes and the assistant message is persisted."
There is no delegate, interceptor, or "about to display" callback of any kind. True "hold the
answer until checked, then reveal" would require replacing ManifoldKit's own rendering — far out
of proportion for this feature. The answer always streams in normally; Ensemble's check runs
strictly afterward.

## There is also no public API to inject or patch a corrective note into the transcript

This looked solvable at first: `ChatMessage`/`MessageStore.insertMessage(_:)` look like a way to
add a plain note, and `ChatViewModel.editMessage(_:newContent:)` looks like a way to patch the
existing message in place. Neither works. `messages`'s setter is `internal(set)` (`ChatViewModel.swift:275`),
so nothing outside the module can assign to it directly. `editMessage` is documented and
implemented as "edits a message and regenerates everything after it" — it starts a brand new model
turn, not a text patch, and calling it from inside `AnswerVerificationPostGenerationTask` would
recursively re-trigger the very task doing the checking. There is no other public insertion point.

**Resolution:** the check's result — confirmed or disputed — lives entirely in `EnsembleStatusView`,
a side channel this app fully owns, the same pattern `SearchActivityStatusView` already established
for web-search status in Phase 6 (which, it turns out, was itself never actually wired into the UI
until this phase — `EnsembleStatusView` is the first status strip either feature actually places in
`MainChatWindowView`). A disputed check shows as a clearly-marked correction card attached to the
status strip, never as a new or edited chat bubble.

## Sequential by design, not just by accident

Ensemble's second-model calls (math-expression extraction, the Python solve, stated-answer
extraction, the web-fact-check review) all run as a plain chain of `await`s inside `EnsembleVerifier.verify(...)`
— no `async let`, no task group. This isn't just the simplest way to write it: this Mac's Ollama
install evicts a model the instant another is loaded (Phase 9's own finding), so two models can
never usefully be resident at once here. The chain also only ever starts after `PostGenerationTask`
fires, i.e. after the primary model's own turn has fully finished — Ensemble's checker model and
the primary answering model are never in flight together.

## The Python subprocess: what's actually trusted, and what isn't

`PythonEnvironmentCommandRunner` only ever launches the system's `python3`, located by checking a
fixed list of absolute paths (`/usr/bin/python3`, both Homebrew prefixes) — same shape as
`AllowlistedCommandRunner.defaultLocateExecutable`. `Process`/`Pipe` with no shell means no
argument, however it's formed, is ever interpreted by a command interpreter. The only script ever
executed is the bundled, fixed `Resources/math_solver.py` — the dynamic math expression is passed
as a plain `argv` entry, never concatenated into Python source.

Inside that script, arithmetic is evaluated by walking a restricted `ast` tree directly (a
whitelist of `BinOp`/`UnaryOp`/`Constant`/calls to `sqrt`/`abs`/`pow` only) — never Python's own
`eval()`. Equation solving requires `sympy` and parses with an explicit empty `global_dict`, so no
Python builtin is reachable through the parsed expression even if `sympy`'s own parser has a gap.
A substring blocklist (`import`, `__`, `open(`, `exec`, `eval`, `;`, …) runs before either path, as
defense in depth. The realistic threat model here is "an LLM hallucinated something weird in the
expression field," not "a remote attacker" — this is a local app solving the user's own homework on
their own Mac — but the layered checks cost little and mean a parsing mistake fails closed
(`{"ok": false, ...}`) rather than silently running something unintended.

`sympy` itself is never installed silently. The splash screen's non-blocking startup check
(`StartupCoordinator.checkSympyAvailabilityIfNeeded()`) only detects whether it's importable;
installing it is an explicit, user-confirmed action on the splash's ready screen, the same place
optional models are already offered. Without `sympy`, equation-solving falls back to the existing
LLM-based check (lower confidence, explicitly marked); pure arithmetic never needs it at all.

## Checker model choice: sent to the same auto router, with the answering model excluded

The first cut of this hardcoded `deepseek-r1:8b` everywhere, reasoning that a single-model-resident-
at-a-time Mac gets no real benefit from picking a "different" model dynamically. That missed the
actual point — a second opinion from the exact same model the first opinion came from isn't
independent at all. Corrected: `EnsembleVerifier.resolveCheckerModelName(...)` sends the same
question through `LocalModelRouter.route(...)` — the identical Phase 2 auto router every normal
answer already goes through — but with whichever model just answered removed from the
`installedModelNames` list the router is told about. The router's own
`installedModelNames.contains(reply.model)` guard then structurally cannot recommend that model
back, and its existing strength-matching system prompt naturally lands on the closest-fitting
*other* installed model — in practice, a `deepseek-r1:8b` (reasoning-only) answer excludes itself
and re-routes among the remaining models, landing on `qwen3:8b` (the mode default / fallback) when
nothing more reasoning-specific happens to be installed. Deliberately does not consult
`ManualModelOverrideStore`'s pin — that pin is about who answers, not who double-checks, and
honoring it here would defeat the whole "must be different" requirement whenever the user has
pinned a model. If only one model is installed at all, there's no alternative to route to, so the
checker call still runs using that same model rather than being skipped outright.

## No new package for math typesetting

Checked first, per this project's standing packages-first rule: neither `swift-markdown-ui` nor
ManifoldKit's own renderer has any LaTeX/math-delimiter support (grepped both checkouts directly —
no hits for `latex`/`katex`/`mathjax`). Adding a new SPM dependency (e.g. `SwiftMath`/`LaTeXSwiftUI`)
requires the user's own action in Xcode's package UI — this agent can't add one unilaterally. Given
that, `MathExpressionBeautifier` does a light Unicode text transform instead (×, ÷, superscript
exponents, a radical sign for `sqrt(...)`) rather than real typesetting — a deliberately reduced
but real scope, not a silent downgrade. Long division specifically can't be represented as Unicode
text at all (the bracket-and-bar layout has no text equivalent), so `LongDivisionView` draws it
directly with `Canvas`/`Path`, the one case genuinely worth a custom view.

## "Check my answer" only ever pops up, never sits as a standing control

`HomeworkAnswerPatternDetector` is a bilingual (EN/JA) heuristic, not a parser — it only looks for
three things (an equation with an answer, a question with an answer, or an explicit check-my-answer
phrase), explicitly conservative so a false negative just means the normal teaching flow runs,
which is always safe. Because `ChatView` has no pre-send hook (the same limitation Phase 8 already
documented for model routing), the detector runs on the debounced `inputText` stream while she's
still typing, surfacing a dismissible banner rather than intercepting the actual send.
