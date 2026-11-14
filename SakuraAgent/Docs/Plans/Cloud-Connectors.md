# Cloud Connectors (Anthropic, OpenAI, Gemini, Kimi)

**Status:** Implemented, awaiting manual verification — connector model, Keychain + in-memory `SecureString` key handling, one-shot clients, Settings pane, panel/vision integration, startup coverage and indicators are built and unit-tested; and the ManifoldKit main-chat wiring (explicit pick only) are built and unit-tested. Only manual verification with a real key remains. Independent of `Homework-Page-Scan.md`.

`AGENTS.md` says the app is **Ollama first**; cloud members are *discouraged* — through visual warnings and dismiss buttons, not by being blocked — but may sit on a panel alongside the local models. They must carry warnings and visual indicators, the user must be told what they are sending, and it must always be visible that a cloud provider is in the mix. This plan is built to those rules, and is the planning-doc entry for extending Phase 8's Ollama decision; `Docs/Decisions/Phase8-Main-UI-Integration.md` gets an "extended for opt-in connectors" note when it is implemented.

## AGENTS.md conformance
| Rule | How this plan meets it |
|---|---|
| Ollama first | Default model, router model and every fallback stay local; `quickStart` still registers Ollama, and adds the cloud registrar only while a connector is enabled; a cloud model is never auto-selected as the main chat model (explicit user pick only) |
| Cloud discouraged (visual + dismiss buttons) | Off by default; enabling shows a warning sheet; a visible warning banner/indicator appears when cloud is eligible for a send, each with a **Dismiss** button (dismiss hides the banner for that chat/session; the small indicator itself stays whenever cloud is actually in use) |
| Cloud can join a panel with local models | Enabled, allowed cloud models are panel members alongside the router's local picks (they run in parallel, using no local memory); local picks are never displaced by them |
| Warned of what is sent | Warning sheet and pre-send popover list exactly what leaves the Mac (message text, attached images and documents, earlier messages in the conversation, other agents' notes forwarded in the panel brief); a per-turn record shows what went to which service |
| Visual indicators that cloud is in the mix | Pre-send indicator when a cloud connector is eligible for the current mode and send; in-use badge on panel notes and bubbles; both hidden when everything is local |
| Network client pattern (protocol, own file, `<Provider><Feature>…Client`, never bundled with tested logic) | `<Provider>OneShotChatClient` per provider (like `OllamaOneShotChatClient`) plus `<Provider>PanelMemberClient` / `<Provider>ImageDescriber` in their own files |
| Community packages over hand-written code | Claude/OpenAI/Kimi use ManifoldKit's backends; before writing the Gemini client, search for a maintained community Swift package (none is linked today — only `GoogleAPIClientForREST_Safebrowsing`); hand-write only if nothing suitable exists |
| Tests, 90% coverage; no deprecated API; descriptive names | Test list below; non-deprecated URLSession APIs only |
| Planning standards | Header, status, checklist, summary, objective, phases; stored under `Docs/Plans/` |
| Build, tests, packages in the plan | Build + full suite in Verification; packages section below |

## Checklist
- [x] Search for a community Gemini Swift package before hand-writing the Gemini client — found atacan/GoogleGenerativeLanguage, GeminiKit, Sophon, Firebase AI Logic; each adds a large dependency tree (OpenAPI runtime or all of Firebase) for one endpoint, so the client is hand-written (`GeminiOneShotChatClient`)
- [x] Connector model: `ConnectorService`, settings store, Keychain key store
- [x] ManifoldKit wiring for Claude / OpenAI / Kimi as main chat models — explicit pick in the model menu only (local stays default, never persisted); key copied into ManifoldKit's keychain only while a cloud model is active and removed on return to local; no endpoint row is stored so ManifoldKit's launch sweep deletes any leftover; Kimi uses system TLS validation (no pins shipped for api.moonshot.ai); not exercised against a real provider
- [x] One-shot clients: Anthropic, OpenAI-compatible (OpenAI + Kimi), Gemini
- [x] Settings → Connectors pane (key, Test, enable, models)
- [x] Privacy warning sheet on enable (lists exactly what is sent); per-mode "Allow cloud" switches
- [x] API keys never held as plain strings: `SecureString` (XOR-masked, mlock'd, zeroed on free; revealed only inside a closure); keys reach the network only as a header set when the request is built
- [x] Ollama-first defaults enforced (default/router/fallback local; cloud never auto-selected as main model)
- [x] Pre-send cloud indicator/warning with Dismiss button + per-turn "what was sent" disclosure
- [x] Panel + image-describer use of cloud models
- [x] Startup coverage counts enabled connectors
- [x] Cloud-service badge (hidden when all local)
- [x] Phase 8 decision note
- [ ] Tests, build, manual verification with a real key

## Summary
Optional cloud models you can switch on in Settings, used next to the local ones: as Ensemble panel members, as the image reader, and (Claude, OpenAI, Kimi) as the main chat model. An enabled connector counts toward the startup code / vision / general / thinking check.

## Objective
- Off by default; nothing leaves the Mac until a connector is enabled **and** the current mode allows cloud.
- Clear, honest indication whenever a cloud service was involved.

## Swift packages: none needed
The app already links all of ManifoldKit's products — `ManifoldCloudSaaS` (Claude + OpenAI backends), `ManifoldCloudCore`, `ManifoldSecrets` — plus `KeychainAccess`. There is nothing to download or add in Xcode. "Installing" a connector means entering its API key and pressing **Test connection** in Settings (a download-style button doesn't apply — no SDK is involved). Gemini uses a small client written in the app over plain HTTPS.

## Phases
1. **Model & storage** (`Features/Connectors/`): `ConnectorService` (local, anthropic, openai, gemini, kimi), `ConnectorSettingsStore` (enabled flags, chosen models, per-mode allow-cloud; all default off), `ConnectorKeyStore`. Keys are written with ManifoldKit's `KeychainService.store(key:account:)` under a **stable account per provider** (ManifoldKit's loader reads them itself; the app's `KeychainAccess` can't feed it), and endpoint records are **inserted into `bootstrap.endpointStore`** so the launch-time keychain reaper doesn't delete them. Our own one-shot clients read the same entry.
2. **Main chat model**: `quickStart(backends: [OllamaBackends.self, CloudSaaSBackends.self], includeDefaultBackends: false, …)` only when a connector is enabled. Claude → `.claude`; OpenAI → `.openAI`; Kimi → `.custom` with baseURL `https://api.moonshot.ai` (ManifoldKit appends `v1/chat/completions`). `ChatRuntimeCoordinator.selectEndpoint(modelName:)` becomes provider-aware (it hard-codes `.ollama` today). Gemini's OpenAI-compatible path doesn't match ManifoldKit's fixed URL builder, so Gemini is panel/vision-only for now.
3. **Pinning**: ManifoldKit pins only Anthropic/OpenAI; add `api.moonshot.ai` and `generativelanguage.googleapis.com` to `PinnedSessionDelegate.pinnedHosts` (fall back to `allowUnpinnedCredentialedHosts` for just those hosts if real pins can't be obtained, and show that in Settings).
4. **One-shot clients**, following AGENTS.md's inference-client shape: a narrow protocol per feature (`PanelMemberClient`, `ImageDescribing` already exist), a shared per-provider transport in its own file (`AnthropicOneShotChatClient` for `/v1/messages`, `OpenAICompatibleOneShotChatClient` for OpenAI and Kimi, `GeminiOneShotChatClient` for `generateContent`), and thin `<Provider>PanelMemberClient` / `<Provider>ImageDescriber` files on top. Real network code never shares a file with tested logic. Gemini: search for a community Swift package first; hand-write only if none fits. No live calls in tests; a fake HTTP transport verifies request/response.
5. **Settings → "Connectors"** (`SettingsSection.connectors`, `CloudConnectorsSettingsSectionView`): **Local (Ollama)** first with a desktop icon as the always-on connector, then Anthropic, OpenAI, Gemini, Kimi. Each cloud row: key `SecureField`, model picker (fetched from the provider's models endpoint after a successful Test), Test connection, enable toggle, status. **Enabling shows a privacy warning sheet** that lists exactly what will leave this Mac for that provider — the message text, attached images and documents, earlier messages in the conversation, and (in a panel) the other agents' notes included in the brief — and must be confirmed; the sheet also states that local models are preferred and cloud use is optional. A **per-mode "Allow cloud" switch** list, default off, with Homework Helper called out explicitly.
6. **Panel, router, coverage**:
   - *Ollama first.* The default model for every mode, the router model, and every fallback stay local. A cloud model becomes the main chat model only when the user picks it explicitly in the model picker (labelled with its service).
   - *Panel*: `routePanel` keeps choosing local models as it does now; enabled, allowed cloud models are added as extra members alongside them (treated as "small" — no local memory — so they run in parallel). A cloud member never replaces a local pick.
   - *Image describer*: a local vision model is used when one is installed; a cloud vision model is used when none is (and the mode allows cloud) or when the user pins it.
   - *Coverage*: `ModelCoverage.missingCategories` takes enabled connector models and their strengths, so an enabled connector satisfies a category. The startup prompt notes "covered by <connector>" and keeps offering the local install as a dismissible suggestion.
7. **Visual indicators** (both hidden when everything is local):
   - *Before sending*: a cloud warning banner above the input (with a **Dismiss** button) plus a small cloud indicator beside the Send button whenever a cloud connector is eligible for the current mode and message ("Cloud on: Anthropic"). The popover lists what would be sent; clicking it jumps to the Connectors pane. Dismiss hides the banner for the rest of that chat; the small indicator stays while cloud is eligible.
   - *In use*: `EnsembleAgentNote` gains a `service`. The thinking strip, the reply's Thinking block, and bubbles from a cloud main model show a small corner icon naming the service.
   - *After*: the badge's popover records what was sent to which service for that turn (text, images, notes). `ConnectorService` owns the icons (SF Symbols for Local and neutral symbols for the clouds; official brand logos would need a licensing review and aren't included).

## Critical files
New: `Features/Connectors/*`, `Views/CloudConnectorsSettingsSectionView.swift`, `Views/CloudWarningSheet.swift`.
Modified: `ChatRuntimeCoordinator.swift`, `LocalModelRouter.swift`, `EnsemblePanel.swift`, `PanelChatView.swift` (pre-send indicator), `EnsembleStatusReporter.swift`, `EnsembleThinkingView.swift`, `PanelChatView.swift`, `ModelCoverage.swift`, `StartupCoordinator.swift`, `MissingModelsPromptView.swift`, `SakuraAgentSettingsView.swift`, `Docs/Decisions/Phase8-Main-UI-Integration.md`.

## Tests
Ollama-first defaults (default/router/fallback local; cloud never auto-selected; cloud added to the panel without displacing local picks); pre-send banner/indicator visibility and Dismiss behavior; what-was-sent disclosure contents; request building/parsing per client; connector settings defaults (everything off, Homework Helper off); a mode without the allow switch never reaches a cloud client; coverage with connector strengths; badge hidden when all-local and shown when any cloud used; key-store round trip.

## Verification
Build + full suite. Manual with a real key (start with Anthropic or OpenAI): Test connection → enable → warning sheet → panel run shows the badge → an all-local run shows none; disable cloud in Homework Helper and confirm nothing is sent; relaunch and confirm keys survive (reaper check); remove local vision/code models and confirm an enabled connector clears the startup alert.

## Risks
- ManifoldKit's pinning, reaper and `.custom` backend behavior were read from source, not run — verify with a real key before relying on Kimi/Gemini.
- Cloud costs and rate limits are the user's; surface provider errors plainly.
- Sending children's homework to third parties is a real privacy choice — hence the defaults.
