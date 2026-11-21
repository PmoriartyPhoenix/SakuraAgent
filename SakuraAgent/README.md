# SakuraAgent

A native macOS SwiftUI chat app that runs entirely on local models served by Ollama — no cloud
LLM calls. Built for one family: Website Helper walks through building a Wix site with a
floating, always-on-top checklist; Homework Helper gives hints instead of answers; General
Helper handles everyday computer questions and can search the web when it doesn't know
something. A lightweight local router picks which installed model answers each question, with a
manual override always available. The UI understands English and Japanese, with auto-detection
and a manual switch.

See `Docs/Architecture/SakuraAgent-Application-Plan.md` for the full plan and its checklist, and
`Docs/Decisions/` for the architecture decisions and real findings made while building each
phase (what was tried, what broke, what the evidence actually showed).

## Requirements

- macOS 27+ on Apple Silicon.
- [Ollama](https://ollama.com) installed via Homebrew (`brew install ollama`). The app detects
  whether Ollama is installed and running at launch, and offers to install/start it and pull any
  missing required models, with a visible console and a Cancel button.
- The required and optional models are listed in `Resources/RequiredModelManifest.json` — edit
  that file to change them without a rebuild.

- Python 3 with [SymPy](https://www.sympy.org) for the deterministic math check (the app checks
  for it at launch).
- Node.js 18 or newer (optional — Homebrew installs the current release, Node 26 at the time of
  writing) for the step-by-step algebra display (distribute, FOIL, collect like terms, via the
  [mathsteps](https://github.com/google/mathsteps) library). On first launch the app offers to
  install it: "Install Node with Homebrew" when Homebrew exists, otherwise instructions for
  nodejs.org. The mathsteps package is then installed into the app's own folder
  (`~/Library/Application Support/SakuraAgent/MathSteps`), never globally. Without it, math is
  still solved — just without the intermediate steps.

The app is **not sandboxed** (it needs to run `brew`/`ollama` commands directly), which is a
deliberate trade-off for personal/family use — see `Docs/Decisions/Sandbox-And-Entitlements.md`.
This rules out Mac App Store distribution but isn't a concern for direct installation.

## Features

- **Website Helper** — upload a Markdown plan (a task-list checklist); a floating window stays
  above the browser with hover guidance on each step, and a quick-ask field for in-context
  questions.
- **Homework Helper** — escalating hints rather than answers, with a guardrail that redacts any
  hint that would leak the final answer, even under direct or manipulative requests.
- **General Helper** — everyday computer tasks and general questions; confirms before describing
  risky steps (deleting files, changing system settings); can search the web (self-hosted SearXNG)
  when it doesn't know something, with sources cited in the reply.
- **Model routing** — a small router model classifies each question and picks the best installed
  model from a configurable strengths catalog (`Resources/ModelCapabilityCatalog.json`); a model
  picker in the toolbar always lets you pin one manually instead.
- **Bilingual** — automatic English/Japanese detection with a manual override; the splash
  screen's title fades between both languages until one is resolved.

## Architecture

- UI, chat session, and Ollama model loading: [ManifoldKit](https://github.com/ManifoldKit/ManifoldKit)
  (`ChatView`, `ConversationRuntime`, SwiftData persistence, the `OllamaBackend`/`APIEndpointRecord`
  endpoint model).
- Routing, web search, floating checklist, and the install/update console are this app's own code,
  organized by feature under `Contents/Features/`.
- `OllamaChatManager` (`Contents/Features/OllamaChatManager/`) is a standalone, two-step
  classify-then-answer chat actor talking to Ollama directly with explicit `keep_alive` control —
  built as its own self-contained utility, deliberately **not** wired into the app's live chat
  path (the catalog-driven router above already covers that with more capability). See
  `Docs/Decisions/Phase11-OllamaChatManager.md` for why.

```
Contents/
├── Features/      one directory per feature area (ServiceStartup, ModelRouting, Language,
│                  WebsiteHelper, GeneralHelper, FloatingChecklist, WebSearch, HomeworkHelper,
│                  ChatIntegration, OllamaChatManager)
├── Models/        shared data types (modes, routing decisions, plan items)
├── Utilities/     cross-cutting helpers with no feature-specific UI
└── Views/         shared SwiftUI views used by more than one feature
```

## Scripts

Run from anywhere — each script `cd`s to the project root itself.

- `Scripts/build.sh` — builds the app for macOS.
- `Scripts/test.sh` — runs the unit test target with code coverage enabled, writing a `.xcresult`
  bundle to `build/`.
- `Scripts/coverage_gate.sh` — reads that `.xcresult` bundle and fails if any Swift file changed
  vs `origin/main` has under 90% line coverage.
- `Scripts/package.sh` — archives the app. Currently ad-hoc signed (`CODE_SIGN_IDENTITY="-"`); no
  Developer ID certificate exists in this environment, so Developer ID signing, notarization, and
  a `.dmg` export remain deferred — see `Docs/Decisions/Phase9-Router-Evaluation-And-Performance.md`.
- `Scripts/lint.sh` — runs SwiftLint against `.swiftlint.yml`.

## Tests

`SakuraAgentTests/` mirrors `Contents/`'s feature structure, one file per source file, using the
Swift Testing framework (`import Testing`). Every real network client (Ollama, SearXNG) is
deliberately left untested — a fake conforming to its protocol tests the logic layer above it
instead; see any `Docs/Decisions/Phase*.md` for why this pattern was adopted and where it was
first learned. `LocalModelRouterLiveEvaluationTests.swift` is the one opt-in exception: it hits a
real local Ollama install and is skipped by default (gated on the
`SAKURA_AGENT_RUN_LIVE_OLLAMA_TESTS` environment variable), never run in CI.

## Further reading

- `Docs/User-Guide.md` — a short guide for the family (English and Japanese).
- `Docs/Manual-QA-Script.md` — scenarios for a human to run on a real Mac (this project's sandbox
  has no GUI/Accessibility automation).
- `Docs/Architecture/SakuraAgent-Application-Plan.md` — the full plan, phase by phase, with a
  running change log of what was actually built, found, and fixed at each step.
