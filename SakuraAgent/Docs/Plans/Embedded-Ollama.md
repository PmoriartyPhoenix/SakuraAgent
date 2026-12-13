# Embedded Ollama (app-managed server, with external Ollama support)

**Status:** Implemented (built-in server, no Homebrew for Ollama); manual verification on a second user account pending. See `Docs/Decisions/Embedded-Ollama.md`. Independent of `Cloud-Connectors.md` and `Homework-Page-Scan.md`.

`AGENTS.md` says the app is **Ollama first**. Today that depends on the user installing Ollama through Homebrew and the app starting it (`HomebrewServiceLauncher`). This plan lets the app download and run its own private Ollama, the way it already manages SearXNG (`SearxngServiceController`), while still working with an Ollama the user already runs.

## Decisions (recommended)
| Question | Recommendation | Why |
|---|---|---|
| Default | **Detect first, then choose.** If a healthy Ollama is already answering on this Mac, use it (**external**). Otherwise download and run the app's own (**embedded**). | Never starts a second server or downloads gigabytes when one exists. The user can force either in Settings. |
| What counts as "local external" | Ollama answering `GET /api/version` on `127.0.0.1:11434` (the default), or at the address saved in the existing Ollama Server setting. | Matches how every other Ollama call site already finds the server. |
| Embedded transport for the app's own clients | A **Unix socket** if the downloaded Ollama release supports `OLLAMA_HOST=unix://…` (open PRs ollama/ollama #8072 and #19467 — verified at implementation time, not assumed); otherwise loopback TCP on a random free port. | Same privacy model as SearXNG: only this app can connect. |
| Main chat model transport | **Loopback TCP, random port, `127.0.0.1` only.** | ManifoldKit's Ollama backend connects by URL and cannot use a socket. Ollama has no authentication, so the port is reachable by other local processes; this is stated in Settings. An in-app socket-to-loopback bridge is a later option. |
| Models folder | Embedded uses `~/.ollama/models` **if it already exists**, else an app folder, with a clear choice in Settings. | Avoids re-downloading models the user already has; offers a self-contained option. |
| Homebrew | **Optional, offered, never required.** The first startup check (`checkHomebrew`) no longer stops the launch when Homebrew is missing. Homebrew is offered as an alternative way to install Ollama (and Python 3.10+ for SearXNG when none is found), never as the only one. | The embedded Ollama needs no package manager, and a missing Homebrew must not block a clean Mac. |
| Binary source | Official `ollama-darwin.tgz` from Ollama's GitHub releases, **downloaded at first run**, not bundled. | Keeps the app small and licensing simple (MIT); lets the app update Ollama independently. |
| Integrity | Pin to a release tag, verify the published SHA-256, check the code signature with `codesign --verify`, refuse on mismatch. | The app executes what it downloads. |

## Checklist
- [x] Find the current official release and its asset name, checksum and signing details
- [x] Verify whether that release honours `OLLAMA_HOST=unix://…` on macOS (decide socket vs random loopback port)
- [x] `OllamaServerMode` setting: automatic (default), embedded, external — and its store
- [ ] `ExternalOllamaDetector` (probe `/api/version` on the default and saved addresses)
- [x] `OllamaInstallPaths` / `OllamaInstaller` (download, checksum, signature check, extract, quarantine handling)
- [x] `OllamaServiceController` (start `ollama serve` as a child, readiness poll, stop on quit, crash restart limit)
- [x] Private environment for the child (`OLLAMA_HOST`, `OLLAMA_MODELS`, no inherited proxies or `OLLAMA_*` leakage)
- [x] Startup: Homebrew check becomes an informational, non-blocking step (passes with "not installed — optional"); new "Check Ollama" flow replaces the Homebrew install/start prompts when embedded
- [ ] Offer Homebrew without requiring it: an "Install with Homebrew instead" choice in the Ollama prompt and in Settings, shown only when Homebrew is present or the user opts in; Homebrew-managed Ollama is treated as an external server (start/stop through `brew services` only when the user picked it)
- [x] `UpdateChecker` and `OllamaConnectionMonitor` stop assuming Homebrew: embedded updates use the release check, Homebrew's `outdated` query runs only for a Homebrew-managed Ollama
- [ ] SearXNG Python fallback: the Homebrew `python@3.13` install stays an offered step, not an assumed one; a missing Homebrew gives a clear message listing other ways to get Python
- [x] Base URL provider so every Ollama call site and ManifoldKit's `quickStart` use the active server's address
- [x] Settings → Ollama Server: mode picker, detected-external status, embedded version/state, models folder, Repair/Reinstall, "Use external instead"
- [x] Update path: check release version, offer update, keep the previous binary until the new one passes readiness
- [x] `AppDelegate` quit hook stops the embedded server (not an external one)
- [x] Model pulls use the active server (`ollama pull` via the embedded binary or the HTTP pull API)
- [x] Disk-space and first-run progress UI for the download
- [x] Tests (list below), build, full suite
- [ ] Manual verification (list below)
- [ ] Update `AGENTS.md` "Adding a new LLM / model" if any step changes; add a Phase 8 decision note

## Summary
The app can run its own Ollama so a fresh Mac needs no Homebrew and no separate install. If the user already runs Ollama locally it is detected and used instead, and either choice can be forced in Settings.

## Objective
- First launch on a clean Mac reaches a working local model with no manual setup beyond approving downloads.
- An existing local Ollama is never duplicated or disturbed; the app never stops a server it did not start.
- The embedded server is private by default (socket, or loopback only), and what the downloaded binary is allowed to do is pinned and verified.
- Nothing about cloud connectors, panel behaviour or routing changes.

## Phases
1. **Research and decision record.** Confirm the release asset, checksum source, signing identity and socket support; write the result into `Docs/Decisions/` and set the transport (socket vs loopback port). Nothing else starts until this is answered, because the socket answer changes Phase 4.
2. **Mode and detection** (`Features/ServiceStartup/` or a new `Features/OllamaRuntime/`).
   - `OllamaServerMode { automatic, embedded, external }` in an `OllamaServerModeStore` (UserDefaults, non-secret).
   - `ExternalOllamaDetector`: `GET /api/version` with a short timeout against `127.0.0.1:11434` and the saved custom address; returns the version and address, or nothing. Protocol-backed so tests use a fake.
   - `OllamaServerResolver`: automatic → external if detected, else embedded; embedded/external forced as set; produces an `ActiveOllamaServer { kind, baseURL }`.
3. **Install** (`OllamaInstaller`, own file, behind a protocol): download the pinned tarball with progress, verify SHA-256, extract into `Application Support/SakuraAgent/Ollama/<version>/`, run `codesign --verify`, clear the quarantine attribute only for the verified binary, atomically switch a `current` link. Disk-space check first (reuse `DiskSpaceChecker`). Mirrors `SearxngInstaller`/`SearxngPaths`.
4. **Run** (`OllamaServiceController`, modelled on `SearxngServiceController`): launch `ollama serve` through the existing process runner with an explicit minimal environment (`OLLAMA_HOST` = socket or `127.0.0.1:<random port>`, `OLLAMA_MODELS`, `OLLAMA_KEEP_ALIVE` defaults unchanged); poll readiness; restart at most a few times on crash and then show a failed step; stop on quit via the `AppDelegate` hook. Only stops what it started.
5. **Wire the address everywhere.** One `ActiveOllamaServerProvider` replaces the scattered `ollamaServerSettings.baseURL` reads: `OllamaOneShotChatClient`, `OllamaHTTPTransport` users, `OllamaInstalledModelLister`, `OllamaServiceHealthChecker`, `ChatRuntimeCoordinator.selectEndpoint`, and `ManifoldKit.quickStart`'s Ollama configuration. Switching mode at runtime re-points them and reloads the model.
6. **Startup flow, Homebrew optional.** Today a missing Homebrew stops startup before anything else (`StartupCoordinatorTests.homebrewMissingStopsBeforeAnyOtherCheck`). Change that: the Homebrew step records "installed" or "not installed (optional)" and never blocks. The Ollama flow becomes detect → (embedded) download if missing → start → readiness → required-model check (existing). When Homebrew *is* present the Ollama prompt adds a second choice, "Install with Homebrew instead"; choosing it treats the result as an external server. `HomebrewServiceLauncher` and the Homebrew install/start prompts are kept, but only on that path. `UpdateChecker` and `OllamaConnectionMonitor` branch on the active server kind. SearXNG's offered `brew install python@3.13` stays as an offer; with no Homebrew the failure message points to other Python installs. The coverage prompt and "Install suggested" model flow are unchanged but pull through the active server.
7. **Settings → Ollama Server.** Mode picker (Automatic / Built-in / External); live status line ("Using your Ollama 0.x at 127.0.0.1:11434" or "Using built-in Ollama 0.x"); models-folder choice; Repair / Reinstall; version and Update; a plain note that the main chat model uses a local-only TCP port. External address field stays.
8. **Updates.** Check the latest release tag on demand and at startup (existing update check, replacing the Homebrew outdated query for embedded). Install the new version beside the old, switch only after it passes readiness, then delete the old one.
9. **Tests, docs, decision note.** See below.

## Reuse
`SearxngServiceController`, `SearxngPaths`, `SearxngInstaller` patterns; `AllowlistedCommandRunner` (needs a new allowlisted launch command for the embedded binary and its pulls); `FoundationProcessRunner`; `OllamaServiceHealthChecker`; `OllamaConnectionMonitor`; `OllamaServerSettingsStore`; `DiskSpaceChecker`; `UpdateChecker`; the quit hook added for SearXNG.

## Tests
- Detector: reachable, unreachable, wrong service on the port, timeout (fake transport).
- Resolver: automatic picks external when detected, embedded otherwise; forced modes ignore detection.
- Installer: checksum mismatch rejected, signature failure rejected, disk-space failure, atomic switch, interrupted download leaves the previous version intact (fake downloader and process runner).
- Controller: starts with the exact minimal environment, readiness success and timeout, crash restart limit, stop on quit, never stops an external server.
- Base-URL provider: every Ollama call site reads the active address; runtime mode switch re-points them.
- Startup coordinator: new steps and outcomes for each mode; a missing Homebrew no longer stops startup (replaces the existing stop-on-missing test) and shows as optional; Homebrew steps run only when the user picks the Homebrew route.
- Update checker and connection monitor: embedded uses the release check; Homebrew `outdated`/`brew services` only for a Homebrew-managed server.
- Settings model: mode changes, status text for each state.
- No live network or real process in tests; coverage target 90% on touched files, with the real downloader and process launcher kept in their own files per `AGENTS.md`.

## Verification
Build and full suite. Manual:
1. Clean Mac (or a user account) with **no Homebrew and no Ollama**: first launch downloads, verifies, starts, and chats, with no Homebrew prompt blocking it.
2. With Ollama already running (Homebrew or the desktop app): the app uses it and downloads nothing.
3. Force Built-in while an external Ollama runs: both run, the app uses its own, and quitting stops only its own.
4. Kill the embedded server: the app restarts it a limited number of times, then shows a clear failure.
5. Tamper with the cached binary or its checksum: the app refuses to start it and offers Repair.
6. Update to a newer release and confirm rollback if the new one fails readiness.
7. Confirm the embedded server is not reachable from another machine, and that the socket (if used) is mode 0600.

## Risks
- **Socket support is unconfirmed** for released Ollama; the fallback is a loopback port that other local processes could reach. Mitigated by binding to `127.0.0.1` only and saying so in Settings; a bridge can replace it later.
- **Running a downloaded binary** is a trust decision; hence the pinned tag, checksum and signature checks. If Ollama stops publishing checksums or a stable asset name, the installer must fail closed rather than guess.
- **Two models folders** (the user's `~/.ollama` and an app folder) can confuse users; the default reuses an existing one and the setting says which is active.
- **Resource use**: an embedded server the user didn't know about can hold GPU memory; keep-alive and stop-on-quit behaviour stay as they are today, and Settings shows its state.
- **First-run size and time**: the download plus a model pull is large; the UI must show progress and allow cancel.
- **Removing the Homebrew requirement** touches startup, update checking, the connection monitor, `AllowlistedCommandRunner`, `InstallStepChecklist` titles and `SplashScreenView`; each has existing tests that assume Homebrew is mandatory and must be rewritten, not deleted.
- Behaviour changes for current users: anyone with a working Homebrew Ollama must keep working with no prompts — detection-first is what guarantees that.
