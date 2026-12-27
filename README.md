# SakuraAgent

A native macOS SwiftUI assistant that is **Ollama first**: chat, homework help, web-building
guidance and everyday computer help run on local models by default. Optional cloud connectors
(Anthropic, OpenAI, Gemini, Kimi) are off by default, clearly flagged when enabled, and are never
auto-selected as the main chat model.

Built for family use, with English and Japanese support throughout.

## About this project

SakuraAgent was made for my family, and that is its purpose. I've posted it here so anyone who
wants to can use it too, but it is built around my family's needs first.

**It is unsigned.** I don't have an Apple Developer account, so the app is not code-signed with a
Developer ID or notarized. macOS will warn you the first time you open it. **Use it at your own
risk**, and see the [license](LICENSE) for the terms (no warranty).

To open it the first time, drag SakuraAgent to Applications, then right-click the app and choose
**Open** (or go to System Settings > Privacy & Security and choose **Open Anyway**). Download the
latest `.dmg` from the [Releases page](https://github.com/PmoriartyPhoenix/SakuraAgent/releases).

> **Documentation:** [`SakuraAgent/Docs/`](SakuraAgent/Docs/)
> - [User Guide (English / 日本語)](SakuraAgent/Docs/User-Guide.md)
> - [Application Plan](SakuraAgent/Docs/Architecture/SakuraAgent-Application-Plan.md)
> - [Architecture decisions](SakuraAgent/Docs/Decisions/)
> - [Feature plans](SakuraAgent/Docs/Plans/)
> - [Manual QA script](SakuraAgent/Docs/Manual-QA-Script.md)

## Capabilities

### Assistant modes
- **General Helper**: everyday questions and computer how-tos. It confirms before describing
  risky steps (deleting files, changing system settings). It can search the web when it needs
  current information, with sources cited.
- **Website Helper**: upload a Markdown task-list plan (for example, building a Wix site). A
  floating, always-on-top checklist follows you into the browser, with hover guidance on each step
  and a quick-ask field.
- **Homework Helper**: escalating hints instead of answers. A guardrail redacts any hint that
  would leak the final answer, even under direct or manipulative requests.
- **Custom modes**: define your own assistant modes with single-chain inheritance.
- **Auto mode detection**: the app classifies each question and routes it to the right mode.
- **Response tone**: per-mode voice (friendly, formal, playful, concise). Homework Helper blocks
  tones that could undermine its hint-only behaviour.

### Models and routing
- **Automatic model routing**: a small router model picks the best installed model per question
  from a configurable strengths catalog (`Resources/ModelCapabilityCatalog.json`). You can pin a
  model from the toolbar at any time.
- **Ensemble verification**: a panel of local (and optionally cloud) models answers in parallel,
  and an independent second-model check runs after each turn.
- **Deterministic math**: Python/SymPy verifies arithmetic instead of trusting model output, with
  optional step-by-step algebra display via [mathsteps](https://github.com/google/mathsteps).
  "Check my answer" is available for homework.
- **Cloud connectors** (optional): API keys are stored in the Keychain. A warning and indicator
  appear whenever cloud is eligible for a send.

### Input
- **Homework page scan**: import from iPhone (Continuity Camera), use the live camera, or open an
  image. Vision OCR and a vision model read the page, and you correct the result before sending.
- **Equation pad**: handwritten and structured math input with LaTeX rendering.
- **Voice input** and **read-aloud** replies.
- **Document attachments** with passage search over attached files.

### Learning and language
- **English / Japanese**: automatic detection with a manual override, a bilingual splash, and a
  Japanese dictionary (JMdict, JMnedict, KANJIDIC2) with kanji lookup.
- **Grade-level aware**: kanji and replies adapt to the learner's grade level.
- **User preference memory**: learns durable facts about how each person likes things explained,
  and never stores the specifics of the current problem.
- **Visual search**: keyword graphs and a rich-content viewer for images and results.
- **Page-pointer overlay**: arrows and labels drawn over Safari to point at things on a page. It
  uses the Accessibility permission only, and never captures input.

### Safety
- Prompt-safety checking of custom rules (on-device FoundationModels first, local Ollama
  fallback), with declared age range awareness.
- Web content is treated as untrusted data, never instructions. See [SECURITY.md](SECURITY.md).
- Optional Google Safe Browsing gating on app-initiated URL opens.
- Self-hosted SearXNG for private web search.

## Requirements

- macOS 27 or later, Apple Silicon.
- Ollama is built in: on first launch the app downloads, verifies and runs its own private copy
  (no Homebrew needed, works for every user account) and pulls missing models into
  `/Users/Shared/SakuraAgent`, shared by all users. Settings → Ollama Server can instead connect to
  an Ollama you run yourself. Required and optional models are listed in
  `SakuraAgent/Resources/RequiredModelManifest.json`.
- Python 3 with [SymPy](https://www.sympy.org) for the deterministic math check.
- Node.js 18+ (optional) for step-by-step algebra display.
- Xcode (current) to build from source.

The app is **not sandboxed** because it runs `ollama` (and optional helpers such as `brew`) directly. That rules out Mac App
Store distribution. See
[`Sandbox-And-Entitlements.md`](SakuraAgent/Docs/Decisions/Sandbox-And-Entitlements.md).

## Building

```sh
git clone https://github.com/PmoriartyPhoenix/SakuraAgent.git
cd SakuraAgent
open SakuraAgent.xcodeproj
```

Or from the command line:

| Script | Purpose |
|---|---|
| `SakuraAgent/Scripts/build.sh` | Build the app for macOS |
| `SakuraAgent/Scripts/test.sh` | Run unit tests with coverage |
| `SakuraAgent/Scripts/coverage_gate.sh` | Fail if changed files have under 90% line coverage |
| `SakuraAgent/Scripts/lint.sh` | Run SwiftLint |
| `SakuraAgent/Scripts/package.sh` | Archive the app (ad-hoc signed) |
| `Scripts/build-dmg.sh` | Build Release and package the drag-to-install `.dmg` |
| `Scripts/release.sh` | Full release flow: build, package, checksum, optionally publish |

Tests use the Swift Testing framework. Live-Ollama tests are opt-in via
`SAKURA_AGENT_RUN_LIVE_OLLAMA_TESTS`.

### Build options (versions)

The default build includes every feature. To build only an earlier version, for example the
learning release without Music Mode:

```sh
SakuraAgent/Scripts/build.sh --version 1     # version 1 only (plus anything it requires)
Scripts/build-features.sh                    # list every feature and its version
Scripts/build-features.sh --check            # validate the lists
Scripts/test-build-features.sh               # self-test of the resolver
```

Features are listed per version in `BuildFeatures/vN.features` (v1, v2, v3, ...). A version-N build
includes every feature in v1...vN **plus whatever those features `requires`, even from a later
version**, so shared parts are never left out. Each file is plain text:

```
feature music                 # starts a feature; the name is unique across all files
description What it is.       # shown by the inventory
flag MUSIC                    # optional: a build without it defines NO_MUSIC
requires core other-feature   # optional: features that must be built with it
exclude-dir SakuraAgent/Contents/Features/Music   # folder (from the repo root) left out when not built
exclude-dir SakuraAgentTests/Music                # its tests; also exclude-dir for its resources
exclude Foo.swift             # optional: a single file name or pattern
```

**To add to a version set:** add or edit a `feature` block in that version's file (create `v3.features`
for a new version). Put every source, resource and test file of the feature in a folder listed with `exclude-dir`.
Xcode matches folder patterns unreliably, so the script turns each folder into the names of the files inside
it; those names must be unique in the repository (the script errors if one is not). Run `Scripts/build-features.sh --check`, then build both ways (default and `--version N`).

**Code outside the feature that refers to it** must be wrapped in `#if !NO_<FLAG>` ... `#endif`
(for example the sheet-music tool in `ChatRuntimeCoordinator.swift` uses `#if !NO_MUSIC`). The
feature's own files need no guards, because they are not compiled at all. Organize by feature, not by
what is being worked on: going back to change a v1 feature never needs a different build.

### Packaging a release

```sh
Scripts/release.sh                # build Release, create the DMG and checksum, tag vX.Y.Z locally
Scripts/release.sh --publish      # push the tag and create a GitHub release (needs gh)
Scripts/release.sh --skip-build   # reuse the existing DMG in build/
```

The version is `<major>.<minor>.<build>`: major.minor come from
`MARKETING_VERSION` in the Xcode project, and the patch number is the build
number (git commit count by default; override with `BUILD_NUMBER=n`). The
project file is not modified. Artifacts land in `build/` as
`SakuraAgent-<version>.dmg` and `.dmg.sha256`.

The DMG opens with `SakuraAgent.app`, an `Applications` shortcut, and an arrow
between them for drag-to-install. Styling uses Finder AppleScript, so grant
your terminal Automation access to Finder (System Settings > Privacy &
Security > Automation). The app is ad-hoc signed, so other Macs show a
Gatekeeper warning on first launch.

## Project layout

```
SakuraAgent/
├── Contents/Features/   one directory per feature (routing, ensemble, safety, dictionary, ...)
├── Contents/Models/     shared data types
├── Contents/Utilities/  cross-cutting helpers
├── Contents/Views/      shared SwiftUI views
├── Docs/                architecture, decisions, plans, user guide
└── Resources/           model manifest, capability catalog, licenses
SakuraAgentTests/        mirrors Contents/ one test file per source file
```

## Architecture

- Chat UI, conversation runtime, SwiftData persistence and Ollama endpoints come from
  [ManifoldKit](https://github.com/ManifoldKit/ManifoldKit).
- Routing, ensemble, safety, web search, the floating checklist and the install/update console are
  this app's own code, organized by feature under `Contents/Features/`.
- `OllamaChatManager` is a standalone classify-then-answer chat actor. It is deliberately not wired
  into the live chat path. See
  [`Phase11-OllamaChatManager.md`](SakuraAgent/Docs/Decisions/Phase11-OllamaChatManager.md).
- Real network clients (Ollama, SearXNG) are left untested. Fakes conforming to their protocols
  test the logic above them.

## License

Apache License 2.0. See [LICENSE](LICENSE), [NOTICE](NOTICE) and
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
