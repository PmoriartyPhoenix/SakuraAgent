# Phase 8 Decisions: Main UI Integration with ManifoldKit

This phase replaced `ContentView`'s placeholder with a real ManifoldKit-backed chat window and wired
every prior phase's logic into it. Most of the research here was spent reading ManifoldKit's own
source directly — its model-selection API in particular doesn't work the way a first guess would
suggest, and getting that wrong would have meant building on a fiction.

## `quickStart`, not `ManifoldBootstrap.build` directly

`ManifoldKit.quickStart(backends: [OllamaBackends.self], includeDefaultBackends: false,
configuration:)` is used instead of hand-assembling `ManifoldBootstrap` + `InferenceService` +
`ChatViewModel` separately. Reading `Sources/ManifoldKit/QuickStart.swift` directly showed
`includeDefaultBackends` is an all-or-nothing switch over a *bundle* called "the default backends" —
Ollama and the cloud SaaS families together (confirmed by the log message `quickStart:
includeDefaultBackends=false — ... the default cloud families (Ollama + SaaS) are NOT registered`).
Plain `quickStart(configuration:)` would have linked cloud providers SakuraAgent never wants
selectable; `localOnly(backends:)` excludes Ollama too (it's bundled with the defaults, not with the
on-device Foundation family). The `backends:` + `includeDefaultBackends: false` overload is the only
public path that yields Ollama and nothing else.

## Ollama models are "endpoints," not `ModelInfo` — the single biggest finding this phase

`ChatViewModel.selectedModel: ModelInfo?` looked like the obvious place to plug in Phase 2's router
decision. It is not. Reading `ModelInfo.swift` ("Represents a model available on disk — either a
GGUF file or an MLX model directory") and `OllamaBackends.swift` (`service.registerEndpointBackendFactory
{ provider in provider == .ollama ? OllamaBackend(...) : nil }`) directly showed Ollama is registered
as an **endpoint provider**, the same family as cloud APIs — because from ManifoldKit's point of
view, both are "a server you talk HTTP to, which offers a chooseable model by name," and a local GGUF
file ManifoldKit loads into its own process is a fundamentally different thing. The actual integration
point is:

```swift
viewModel.selectedEndpoint = APIEndpointRecord(provider: .ollama, baseURL: APIProvider.ollama.defaultBaseURL, modelName: modelName)
viewModel.dispatchSelectedLoad()
```

`ChatRuntimeCoordinator.selectEndpoint(modelName:)` is the one place this happens — called from
`init`, `setMode`, `pinModel`, and the debounced router callback, so every path that changes "which
model should answer" goes through the same two lines.

## No pre-send hook — per-message routing is a debounce on `inputText`, not a clean interception

`ChatView` is intentionally monolithic (its own doc comment: "Composition is LAST-WINS... every
*other* customization seam... is a modifier"). It owns its compose bar and its own send action;
there is no `onWillSend`/`beforeGenerate` callback, and `onFirstMessage` fires *after* the first
exchange completes (used for title generation, confirmed by reading `ChatViewModel+WebSearch.swift`'s
sibling files), too late to route that same message. Because `ChatViewModel.respond(to:)`/`sendMessage(_:)`
exist as plain `async` methods, a parallel compose bar bypassing `ChatView`'s own was considered and
rejected — it would mean reimplementing message list rendering, which `ChatView` already owns.

The shipped compromise: `ChatRuntimeCoordinator.handleInputTextChanged(_:installedModelNames:)` is
called from `.onChange(of: coordinator.viewModel.inputText)` and runs Phase 2's `ModelSelector` ~0.4s
after the user stops typing, so `selectedEndpoint` is already set to the routed model by the time they
press `ChatView`'s own send button. A manual pin always short-circuits this (checked first, before
scheduling the debounce). The real gap: a message sent faster than the 0.4s debounce window uses
whatever model was selected before that keystroke, not a freshly-routed one — acceptable given Phase
2's own short-input skip rule means short messages don't need routing anyway, but worth knowing if
this surfaces as a real complaint in Phase 9's manual QA.

## Memory/residency: `KeepAlivePolicy` is app-wide, not per-model

`InferenceService.keepAlivePolicy` is a single setting for whichever model is currently active — not,
as the plan's Phase 2 memory-plan wording might suggest, a per-model table keeping two 8B models
resident with different timeouts simultaneously. `OllamaModelResidencyPolicy.keepAlivePolicy(forModelName:)`
re-evaluates and re-applies this policy every time `selectEndpoint` runs: `.never` (no auto-unload)
for ordinary models, a short `idleTimeout` with `evictOnMemoryWarning: true` for `qwen3.6:27b`. This
manages *this app's own* single active backend's residency. It does not, and cannot through this API,
keep a router model and an answer model loaded in Ollama simultaneously — that's
`OLLAMA_MAX_LOADED_MODELS` and Ollama's own server-side default keep-alive, outside this app's
control, exactly as Phase 2 already documented as an environment requirement rather than something
the app enforces.

## Settings and the update-check console: new coordinator, reused model

The plan says Settings' "Check for Ollama and model updates" action should reuse
`InstallProgressConsoleView`. That view's type is `coordinator: StartupCoordinator` — tightly coupled
to the first-launch phase machine, not reusable for an arbitrary second "run these commands, show the
checklist and output" flow. `UpdateCheckCoordinator` is a new, small coordinator with its own phase
enum, but it reuses `InstallStepChecklist`/`InstallStepChecklistView` (the actual shared piece Phase 1
built so the splash screen and install console wouldn't drift) and `AllowlistedCommandRunner`
directly — a third renderer of the same checklist model, not a fourth independent implementation.

One real behavioral note caught while testing: `UpdateCheckResult.modelNamesToRecheck` is *always*
non-empty for a non-empty manifest (Ollama has no cheap per-model version check, per Phase 1's own
design comment), so `UpdateCheckCoordinator` can only reach `.upToDate` when the manifest itself is
empty. A real manifest always has *something* to offer re-pulling — this is a faithful reflection of
Phase 1's documented reasoning, not a bug, but it means the UI should read as "want to re-check these
models" rather than "something is wrong."

## Floating checklist hosting: a thin host view, not a signature change to Phase 5's content view

Phase 5's `FloatingChecklistContentView` takes `guidanceByStepID: [String: ChecklistItemGuidance]` as
a plain `let` — fine when nothing hosted it yet, not reactive enough once guidance generates
progressively in a live window. Rather than changing that type's signature, `FloatingChecklistHostView`
wraps it: owns `@State private var guidanceByStepID`, drives `StepGuidanceGenerator` in a
`.task(id: progressController.activePlan?.id)`, and lets normal SwiftUI state propagation do the rest.
`FloatingChecklistPanelController.setContent(_:)` (new, small) hosts this once per plan/mode; the host
view's own `.task(id:)` handles further changes without needing to be re-hosted.

## Verification: real build, real tests, real (partial) live run — and what the sandbox couldn't do

- `./Scripts/build.sh` and `./Scripts/test.sh` both green; 251 tests passing (up from 235 after Phase
  7). Several integration points (`ContentView`, `MainChatWindowView`, `ChatRuntimeCoordinator`) show
  real, non-zero coverage from `xcodebuild test` booting the app as test host — same mechanism Phase 3
  documented, now exercising the actual `quickStart`/endpoint-selection path for real against this
  machine's Ollama install during every test run, not just this phase's manual check.
- Launched the real app via `RunProject` against this Mac's actual Ollama install (confirmed
  separately reachable via `curl`). Console output showed the expected sequence precisely:
  `quickStart` completes with no endpoint selected yet (its own diagnostic, correct for that exact
  moment) → `ChatRuntimeCoordinator.init` selects the `qwen3:8b` endpoint and calls
  `dispatchSelectedLoad()` → `event=load.start` → `OllamaBackend configured for qwen3:8b` →
  `event=load.complete`/`load.commit`, 133ms. The repeated `Connection refused` lines logged alongside
  are IPv6-loopback (`::1:11434`) Happy-Eyeballs attempts failing fast before the IPv4 connection
  succeeds — expected dual-stack noise, not a real failure (the successful `load.commit` right after
  confirms it).
- **Could not verify further.** Interactively sending a message and watching a reply stream needs
  GUI or Accessibility automation (`screencapture`, `osascript`, even plain `ps` all hung on a
  permission dialog this sandbox has no way to approve). This is an environment limitation, not a
  code gap — recorded here rather than silently claimed as done. Full interactive verification
  (type a message, see a streamed reply; switch modes mid-conversation; upload a plan and watch the
  floating checklist appear) is exactly what Phase 9's manual QA script already calls for, on a
  machine where that automation is available.

## Touched-file coverage

`OllamaModelResidencyPolicy.swift` and `AssistantMode.swift` are 100%. `UpdateCheckCoordinator.swift`
(91%) and `OllamaConnectionMonitor.swift` (92%) both clear 90% after adding failure/cancel-path and
polling-loop tests respectively. `ChatRuntimeCoordinator.swift` (51%), `MainChatWindowView.swift`
(60%), and `ContentView.swift` (81%) are live-runtime integration glue, partially exercised only by
the real app boot (no dedicated unit tests — there's no way to unit-test a `ManifoldKit.quickStart`
call without a real Ollama server and SwiftData container). `OllamaConnectionBannerView.swift`,
`SakuraAgentSettingsView.swift`, `UpdateCheckConsoleView.swift`, and `FloatingChecklistHostView.swift`
are nearly or fully 0% — each only renders under a UI state this dev Mac's test runs never reach
(Ollama down, Settings sheet opened, a plan actively loaded in Website Helper mode) — the same
documented pattern every prior phase's unhosted/conditionally-hosted views followed. 251 tests
passing total.

## Extended for opt-in cloud connectors (Plans/Cloud-Connectors.md)

The main chat runtime is still Ollama-only (`quickStart(backends: [OllamaBackends.self], ...)`). Cloud providers (Anthropic, OpenAI, Gemini, Kimi) were added only as **opt-in Ensemble panel members and an image reader**, through the app's own one-shot clients — not through ManifoldKit's cloud backends. They are off by default, need a stored key, a confirmed privacy warning and a per-mode "Allow cloud" switch, and are always marked in the UI when used. API keys live in the Keychain and are held in memory only as `SecureString`. A cloud model can also be picked explicitly as the *main chat model* (Claude, OpenAI, Kimi via ManifoldKit's backends, registered lazily on first pick). Local stays the default, the pick is never persisted, and a persistent badge shows while it is active. ManifoldKit reads its key from its own keychain, so a copy is stored there only while a cloud model is active and removed on return to local.

