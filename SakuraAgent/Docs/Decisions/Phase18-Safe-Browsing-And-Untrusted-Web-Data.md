# Phase 18: Google Safe Browsing Gating and Untrusted Web Data — Plan

**Status:** 🟡 Implemented with one documented, out-of-reach limitation (see "Still open" below) — builds clean; no new automated tests yet (same gap as Phases 14-17)
**Location:** `Docs/Decisions/Phase18-Safe-Browsing-And-Untrusted-Web-Data.md`

## Checklist

- [x] `SafeBrowsingAPIKeyStore` — Keychain-backed storage for the Google Safe Browsing API key (first real use of the previously-unused `KeychainAccess` package)
- [x] `SafeBrowsingChecker` + `GoogleSafeBrowsingLookupClient` — wraps the vendored v5 `urls.search` GTLR client; fails open (treated as safe) whenever no API key is configured or the lookup is otherwise unverifiable, fails closed only on an explicit threat match
- [x] Settings field to set/clear the API key, with inline copy stating the check is skipped when it's left blank
- [x] `AllowedWebPageOpener.openIfSafe(_:safeBrowsingChecker:)` — new async path layered on top of the existing https/allowlist gate, added without touching the original sync `open(_:)` so existing passing tests keep covering the old behavior unchanged
- [x] Wired into every app-initiated URL open: `RichContentViewerWindowView`'s image-search "Open this page" link, and both navigation paths in `WebPointerOverlayController` (same-host auto-navigate and user-confirmed pending navigation)
- [x] Confirmed (pre-existing, not new work) that web search results are already treated as untrusted data, never instructions, before reaching the model
- [x] Investigated whether assistant-authored links typed directly into a chat reply (as opposed to links the app itself opens) are also gated — found a real gap; confirmed it is not fixable from app code; documented rather than silently left unaddressed

## Summary

Two closely-related safety properties were requested together: (1) run every website the app opens through Google Safe Browsing, skippable when no API key is set, and (2) make sure anything learned from a web search is treated purely as untrusted text that can never originate an instruction. The second property turned out to already be fully built (Phase 6's `SearchResultSanitizer`/`DocumentAttachmentSanitizer`); this phase's real new work is the first property, plus one honestly-reported residual gap discovered while verifying the second.

## Fail-open on unverifiable, fail-closed only on a real threat

`SafeBrowsingChecker.check(_:)` returns `nil` (meaning: skip, let the caller proceed) whenever the API key is unset/empty, exactly like `ageRangeDescription` already falls back to `BrowsingLevel` in Phase 17 — a missing precondition never blocks the person from using the app, it only disables the extra layer that needs it. A configured key that comes back with an empty threat list resolves to `.safe`; only an explicit, non-empty threat match resolves to `.unsafe(threatTypes:)`, which every call site turns into a blocking alert rather than a silent drop, so the person always knows why a link didn't open.

## The vendored Google client only exposes Safe Browsing v5, not v4

Before writing `GoogleSafeBrowsingLookupClient`, the actual vendored GTLR headers were checked directly rather than assuming the classic `threatMatches.find` (v4) shape from general knowledge. The package only generates v5's `GTLRSafebrowsingQuery_UrlsSearch` (`urls.search`). This turned out better suited to "is this one URL bad" than v4 would have been, and avoided writing code against an API the vendored package doesn't actually expose.

## Confirmed pre-existing: web search data was already untrusted-text-only

Re-reading `SearchResultSanitizer` and its call sites (`SearxngWebSearchRuntime`, all three mode session builders) and `DocumentAttachmentSanitizer` confirmed the exact property asked for here was already in place, built during Phase 6: a system-prompt-level instruction per mode plus an inline preamble wrapped directly around untrusted content at the point it's injected, with an existing passing test (`promptInjectionAttemptInsideASnippetIsJustInertText`) exercising exactly this. No new sanitization code was needed or written.

## Still open / honestly unverified: links the model writes in its own reply text bypass every gate here

`AllowedWebPageOpener.openIfSafe`/`SafeBrowsingChecker` only cover URLs the *app* opens on the person's behalf (image-search results, page-pointer navigation). They do not cover a plain URL the model writes directly into its visible reply (for instance, repeating a link a search result gave it) — ManifoldKit's own `MessageBubbleView.swift` sets `.environment(\.openURL, OpenURLAction { ... })` on the bubble itself, which only intercepts its own `citation://<index>` pseudo-links; every other URL falls through to `.systemAction` (the OS default open), bypassing both the allowlist and the Safe Browsing check entirely.

This was checked for a supported fix from the app side before being reported as a limitation rather than silently left alone:

- ManifoldUI exposes no configurable `OpenURLAction`/link-handler hook on `ChatView`, its theme, or its configuration type — the only place `OpenURLAction` is set at all in the package is inside `MessageBubbleView` itself.
- SwiftUI's environment-value resolution is nearest-ancestor-wins, so even if the app sets its own `.environment(\.openURL, ...)` further up the view tree (e.g. on `MainChatWindowView`), it is shadowed for anything rendered inside a message bubble by the handler the bubble sets on itself.
- `MessageBubbleView.swift` was confirmed to **not** be a vendored, in-tree copy: `Package.resolved` pins it as a remote dependency (`https://github.com/ManifoldKit/ManifoldKit.git`, revision `610c6a538da3e991eff88a510a1a804327974bca`, version `0.79.0`), resolved on demand into `DerivedData/.../SourcePackages/checkouts/`. Patching that checkout file directly would not be a durable fix — it is not tracked by git, isn't part of this repository at all, and is silently discarded and re-cloned clean the next time Xcode resets package caches, cleans `DerivedData`, or the project is built on another machine. Forking ManifoldKit upstream and repointing the dependency at the fork was considered and explicitly declined (adds an ongoing maintenance burden of re-applying the patch across future ManifoldKit version bumps) in favor of recording this as a known limitation instead.

Net effect: a malicious or unsafe URL could reach the person as *clickable visible text* inside an assistant reply without being blocked, even though the same URL would be blocked if the app itself tried to open it. The existing untrusted-data framing (above) still holds — the model cannot be made to *act* on web content as instructions — but a human clicking a link the model happened to quote is a separate exposure this phase could not close without taking on a forked-dependency maintenance burden the author decided against.

## Still open / honestly unverified (test coverage)

No automated tests exist yet for `SafeBrowsingChecker`, `SafeBrowsingAPIKeyStore`, or `AllowedWebPageOpener.openIfSafe` — same gap recorded in Phases 14-17. A fake `SafeBrowsingLookupClient` would make `SafeBrowsingChecker`'s fail-open/fail-closed branches and `openIfSafe`'s three-way result straightforward to cover without a real network call; add before considering this phase done, per `AGENTS.md`'s 90%-coverage standard.
