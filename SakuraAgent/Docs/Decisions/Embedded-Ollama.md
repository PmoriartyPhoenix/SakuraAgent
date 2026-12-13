# Embedded Ollama — what was built

**Status:** Implemented. Plan: `Docs/Plans/Embedded-Ollama.md`.

## Why
Ollama installed through Homebrew worked for one macOS user and failed ("access denied" when starting it) for another: Homebrew's folders and `brew services` belong to the account that installed it.

## Decisions (differences from the plan)
- **Built-in is the default and Homebrew is removed from the Ollama path** (no Homebrew startup step, install, start or upgrade). Homebrew remains only for the optional Node and Python offers. The plan's "detect an existing Ollama first" was dropped: port 11434 is machine-wide, so another account's server could answer.
- **Per-user loopback port** starting at `40000 + uid % 20000`, bound to `127.0.0.1`. At launch `EmbeddedOllamaPortSelector` checks the port is free; if something else owns it, it adds 1,000 (wrapping inside 40000–59999) and retries, then saves the winner. Our own server still running from a previous launch is reused. Unix-socket support was not verified; ManifoldKit needs a URL anyway.
- **Binary:** official `ollama-darwin.tgz`, downloaded on first run into `~/Library/Application Support/SakuraAgent/Ollama/versions/<version>`. Verified by SHA-256 (from GitHub's published asset digest; pinned fallback `EmbeddedOllamaRelease.pinned`) and `codesign --verify --strict`, then switched atomically; failures leave the previous version in place.
- **Models are shared by all users** in `/Users/Shared/SakuraAgent/Ollama/Models` (group `staff`, mode 775, server started with `umask 002`). On every launch, models in `~/.ollama/models` (for example from a Homebrew Ollama) that the shared folder lacks are cloned in (APFS clone: instant, no extra space); a newer manifest replaces an older one. One direction only, and nothing is ever deleted. Models a Homebrew Ollama downloads while the app is running appear at the next launch.
- **Updates:** `EmbeddedOllamaRuntime.isUpdateAvailable()` compares the installed version with GitHub's latest release; models are compared by registry digest (`ModelVersionChecker`). Both feed the existing startup and Settings update flows.
- **External mode** (Settings → Ollama Server) connects to a user-run server and never installs, starts or updates it. Mode changes apply at next launch.

## Limits
- Any local `staff` user can modify shared model files.
- The main chat model talks to a loopback TCP port that other local processes could reach.
- The downloaded program has not been launched in automated tests (fakes only); verify manually on a clean second account.

## Progress
The Ollama download reports real bytes received (first 90% of the row; checking and unpacking fill the rest). Models are pulled through the server's `/api/pull` stream (`OllamaAPIModelPuller`), which gives exact bytes per layer; the overall fraction is bytes received over total bytes. Each checklist row's ring and the bottom bar show these numbers. Downloads only start after the user approves the install prompt. The `ollama pull` program path remains only as the fallback when no puller is supplied (tests).
