# Phase 7 Decisions: Homework Helper (Guide, Don't Answer)

## Replaces, not adds to, Phase 4's interim prompt

`AssistantMode.swift` carried a minimal placeholder for `.homeworkHelper`'s system prompt since
Phase 4, with an explicit comment that Phase 7 would replace it — not duplicate it. This phase
deletes `interimHomeworkHelperSystemPrompt` entirely and points `AssistantMode.systemPrompt` at the
real `HomeworkHelperSession`, so there's exactly one place Homework Helper's prompt wording lives.

## The correct answer is computed, held, and discarded — never surfaced on a type

The plan's "works out the correct answer privately (not shown)" is enforced structurally, not by
convention: `HomeworkAnswerChecker.check` asks the model for `correct_answer` inside the structured
JSON reply (so the app *has* it, to run the guardrail check against), but `HomeworkCheckResult` —
the type every caller actually receives — has no field for it at all. The only way the computed
answer is ever used is as an input to `HomeworkGuardrailFilter.filterHint`, after which it's
discarded. There is no code path by which it reaches a view.

## Guardrail: redact, not regenerate

The plan says `HomeworkGuardrailFilter` "regenerates or redacts" a leaking hint. This phase always
redacts (substitutes a generic fallback hint) rather than regenerating, because regeneration means
asking the model again — a second network round-trip — and nothing at this layer owns a retry loop
or a call budget for that (compare `WebSearchCoordinator`'s explicit per-round cap in Phase 6, which
exists precisely because retries need a limit). Redaction is a pure, synchronous, fully-testable
operation; regeneration is a Phase 8/9 concern once a real conversation loop exists to drive it.

## Reasoning-stripping is a plain string split, not a parser

`HomeworkAnswerChecker.stripReasoning` looks for a literal `</think>` and takes everything after it.
`deepseek-r1` wraps its chain of thought in `<think>...</think>` before the actual reply (plan:
"strip its reasoning output so only the verdict and hint are shown") — this is confirmed behavior
for that model family, not guessed. A no-op when there's no closing tag, so a model that doesn't
wrap reasoning (or a fake test client) is unaffected.

## "The answer checker never searches" is true because there's nothing to call

`HomeworkAnswerChecker` has no `WebSearchCoordinator`/`WebSearchQueryPolicy` dependency anywhere in
its initializer or methods — not a disabled flag, not a setting defaulted to off, just no reference
to search at all. The plan's constraint is satisfied by what the type *doesn't* import, the same
structural-guarantee pattern Phase 6 used for query privacy.

## Escalating hints: a clamped integer level, not a model-driven decision

`HomeworkHelperSession.systemPrompt(hintLevel:)` clamps to `0...2` and switches on it directly —
whatever decides *when* to escalate (she asks again, she says she's still stuck) is conversation-level
logic that needs a real chat loop (Phase 8). This phase only builds the three levels of prompt text
and guarantees they're distinct from each other, which is what's testable without one.

## Touched-file coverage

`HomeworkGuardrailFilter.swift`, `HomeworkAnswerChecker.swift`, and `AssistantMode.swift` are 100%;
`HomeworkHelperSession.swift` is 95%. All clear 90%. `OllamaHomeworkCheckerInferenceClient.swift`
(real network call) is 0%, written in its own file from the start — the same pattern Phase 6
established after Phase 5 first learned the lesson the hard way. 235 tests passing total.
