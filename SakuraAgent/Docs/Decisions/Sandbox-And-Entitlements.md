# Sandbox and Entitlements

**Date:** 2026-10-04

**Decision:** App Sandbox is disabled for the `SakuraAgent` target (`ENABLE_APP_SANDBOX = NO`). No `.entitlements` file is added.

**Why:** Phase 1 (`HomebrewServiceLauncher`, `AllowlistedCommandRunner`) must launch `brew` and `ollama` as external processes via Foundation `Process`. The App Sandbox does not offer an entitlement that permits launching arbitrary non-embedded executables — there is no supported way to do this sandboxed. This matches the trade-off already recorded in the plan (§3, §7 risks): personal/family use, not Mac App Store distribution.

**Consequences:**
- The app cannot be distributed through the Mac App Store in this form.
- No sandbox-related entitlements (outgoing network, file access, etc.) are needed, since none of the sandbox's restrictions apply. Regular process-level permissions (e.g. local network access prompts for reaching `localhost:11434`) still apply as normal for any non-sandboxed Mac app.
- If App Sandbox is ever reintroduced (e.g. a future non-`brew` distribution path), `AllowlistedCommandRunner` and the Homebrew/Ollama install flow would need to be redesigned around an XPC helper or a pre-installed, non-sandboxed command-line companion — out of scope for now.

**How to apply:** Do not re-enable App Sandbox for this target without first redesigning the Phase 1 process-running flow.

## Update (Music window, 2026-12)

The Music window listens to the microphone (Play Along, Learn to Write, Tune, Transcribe). No audio-input entitlement is needed because App Sandbox stays off (`com.apple.security.device.audio-input` only applies to sandboxed apps). The microphone needs only `NSMicrophoneUsageDescription`, which already existed for voice input; its text (and its Japanese) now also names the Music window. Speech recognition keeps its own description. Microphone access is requested the first time a listening part starts, and stops when the part or the window closes.
