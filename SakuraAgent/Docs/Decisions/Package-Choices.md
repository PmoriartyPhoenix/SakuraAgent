# Package Choices

Decisions about third-party packages adopted (or rejected) per the "community packages first" coding standard. Each entry records what was tried, what was decided, and why.

## Command running: Foundation `Process`, not `swift-subprocess`

**Date:** 2026-10-04

**Context:** Phase 0/1 needs a way to run a fixed set of `brew`/`ollama` commands (`AllowlistedCommandRunner`, `ProcessRunner`) without a shell, with streamed output and cancel support. The plan listed Apple's `swift-subprocess` as a candidate to verify against Foundation's built-in `Process`/`Pipe`.

**Decision:** Use Foundation `Process` and `Pipe` directly. `swift-subprocess` could not be resolved/added to the project (package resolution failed in Xcode).

**Why:** `Process`/`Pipe` are already available with no SPM dependency, and fully support running a command without a shell, streaming output, and terminating (polite terminate, then force kill) — the exact requirements in Phase 1. No functionality is lost by skipping the package.

**How to apply:** Build `ProcessRunner` and `AllowlistedCommandRunner` (Phase 1) on top of `Process`/`Pipe`. Do not re-attempt adding `swift-subprocess` unless a future requirement specifically needs it.

## ManifoldKit: repository and version

**Date:** 2026-10-04

**Context:** The plan flagged ambiguity between two possible ManifoldKit URLs (`github.com/ManifoldKit/ManifoldKit.git` vs `github.com/roryford/ManifoldKit`).

**Decision:** `https://github.com/ManifoldKit/ManifoldKit` is canonical. Confirmed by reading the checked-out package source: `ManifoldKit/Package.swift`'s own header comments reference companion packages at `https://github.com/ManifoldKit/manifold-mlx` and `https://github.com/ManifoldKit/manifold-llama`. The resolved version, confirmed via `xcodebuild`'s package resolution output, is **0.79.0** — past the v0.48 product split the plan's source comments describe, but still pre-1.0 (the "P7 1.0 clean-up" referenced in the source is an internal packaging milestone name, not evidence of a 1.0 tag).

**Why:** The source comments are useful context but not a substitute for the actual resolved version; `xcodebuild`'s "Resolved source packages" output is authoritative.

**How to apply:** No action needed; the package is already added and resolving correctly at 0.79.0. If re-adding on a fresh checkout, use `https://github.com/ManifoldKit/ManifoldKit` with `.upToNextMinor` (0.x releases can change the API, per the plan's original caution).

## ManifoldOllama: capabilities confirmed

**Date:** 2026-10-04

**Context:** Phase 1/2 need model listing, a reachability/health check, and streaming generation from the local Ollama server.

**Decision:** `ManifoldOllama` covers all three. `OllamaModelListService.fetchModels(from:)` (`ManifoldKit/Sources/ManifoldOllama/OllamaModelListService.swift`) calls `GET /api/tags` and returns `[RemoteModelInfo]`; a thrown error from this call doubles as the Phase 1 health check (no separate ping endpoint exists or is needed). `OllamaBackend` plus `OllamaStreamEventExtractor`/`OllamaPayloadHandler` handle streaming generation. `OllamaModelProbe.probeShow` additionally exposes per-model capability data (thinking mode, context length, tool support) via `/api/show`, which is useful input for the Phase 2 `ModelCapabilityCatalog`.

**Why:** Confirmed by reading the source directly rather than assuming from the package name.

**How to apply:** `OllamaServiceHealthChecker` (Phase 1) can wrap `OllamaModelListService.fetchModels` rather than writing a bespoke health endpoint call. `LocalModelRouter`/`ModelCapabilityCatalog` (Phase 2) can use `OllamaModelProbe` for real capability data instead of a hand-maintained guess.

## Markdown: swift-markdown for parsing, Foundation for chat, swift-markdown-ui reserved for plan rendering

**Date:** 2026-10-04

**Context:** The plan needed a decision between ManifoldKit's own renderer and `MarkdownUI` for display, and confirmation that `swift-markdown` fits the `.md` plan-import parsing need.

**Decision:** ManifoldKit's chat UI (`AssistantMarkdownView.swift`) renders assistant messages with Foundation's native `AttributedString(markdown:)` — it does not use `swift-markdown-ui` or `cmark-gfm` internally. `swift-markdown` (Apple) is adopted for `MarkdownPlanImporter` (Phase 4) to parse headings and task-list items into `WebsitePlanStep` models. `swift-markdown-ui` is kept available for rendering the imported plan's content in the main window or floating checklist (Phase 4/5), since that needs richer block-level rendering than chat bubbles do.

**Why:** Confirmed by reading `ManifoldKit/Sources/ManifoldUI/Views/Chat/AssistantMarkdownView.swift` directly — no conflict between ManifoldKit's internal rendering and adding these packages for plan-specific needs.

**How to apply:** Use `swift-markdown`'s `Document`/`Markup` walker in `MarkdownPlanImporter`. Reach for `swift-markdown-ui` only when rendering plan content outside the chat transcript (plan view, floating checklist); never reimplement chat-bubble rendering with it.

## Floating panel: no ready-made package fits, build a thin `NSPanel` wrapper

**Date:** 2026-10-05

**Context:** Phase 5 needs an always-on-top checklist window that stays visible while the browser is
the active app, follows the user across Spaces and over full-screen windows, and never steals focus.
The plan's Dependencies table already flagged one candidate (`FloatingPanel` from
`UsefulThingsSwiftUI`) as a poor fit (no titlebar, dismisses on focus loss) and asked Phase 5 to
re-check the Swift Package Index before building a custom wrapper.

**Decision:** No SPM package is listed among this project's resolved dependencies that provides a
configurable, non-activating, all-Spaces `NSPanel` (confirmed: the resolved package list has no
floating-panel entry). Built `FloatingChecklistPanelController` as a thin wrapper instead — the
handful of AppKit properties the plan calls for (`level`, `styleMask`, `hidesOnDeactivate`,
`collectionBehavior`, frame autosave) don't justify a dependency, and a thin wrapper keeps every
setting visible and testable in one place.

**How to apply:** If a well-maintained package surfaces later that specifically supports
non-activating + all-Spaces + full-screen-auxiliary behavior together, it can replace
`FloatingChecklistPanelController`'s internals without changing its public interface.

## Global show/hide shortcut: `KeyboardShortcuts` (sindresorhus), confirmed

**Date:** 2026-10-05

**Context:** Phase 5 needs a user-customizable global shortcut to show/hide the floating checklist
window. The plan listed `KeyboardShortcuts` as a candidate to verify.

**Decision:** Adopted. Confirmed by reading the resolved package directly (`SourcePackages/checkouts/KeyboardShortcuts`,
version 3.1.0): `KeyboardShortcuts.Name` registers a named shortcut, `KeyboardShortcuts.onKeyUp(for:action:)`
listens for it, and `KeyboardShortcuts.Recorder` is a ready-made SwiftUI view for letting the user
pick their own binding — exactly what `GlobalChecklistShortcut` needs, with no custom key-event
handling to write.

**Why:** Fully sandboxed-compatible, stores the user's chosen binding in `UserDefaults` itself, and
warns the user if a shortcut conflicts with the system or the app's own menu — all handled by the
package.

**How to apply:** Register the show/hide shortcut's `KeyboardShortcuts.Name` once at launch;
`GlobalChecklistShortcut` wraps `onKeyUp` so the rest of the app never calls the package directly. A
`KeyboardShortcuts.Recorder` for re-binding it belongs in Settings (Phase 8).
