# Phase 4 Decisions: Assistant Modes, Website Helper, General Helper, Plan Upload

## Scope actually built vs. what the plan's wording might suggest

The plan's Phase 4 heading groups several items that, on closer reading, belong to other phases
already on the checklist:

- **Homework Helper's real system prompt** (`HomeworkHelperSession`, Socratic hints, never revealing
  the answer) is explicitly Phase 7's deliverable. `AssistantMode` still needs a case for it now
  (the enum is "extensible" and the dropdown should list all three modes), so
  `AssistantMode.systemPrompt(language:)` returns a minimal interim prompt for `.homeworkHelper` —
  honest about guiding without answering, but without Phase 7's guardrail filter, answer checker, or
  escalating-hint design. Phase 7 replaces this; it isn't a stand-in for that phase's work.
- **Hosting the mode dropdown and the upload-plan button in an actual toolbar** is Phase 8's
  explicit item ("Toolbar: mode dropdown, language selector, model picker..., upload-plan button").
  `AssistantModeSelector` and `WebsitePlanHistoryView` are built and ready, same "ready but not yet
  hosted" pattern as Phase 2's model picker and Phase 3's language selector before `ContentView`
  existed to host it — except here, Phase 8 is explicitly where hosting happens, so it's not pulled
  forward.
- **Sharing plan progress live with the floating checklist** needs the floating window itself
  (Phase 5), which doesn't exist yet. `WebsitePlanProgressStore` persists progress now; Phase 5 adds
  whatever observable wrapper the floating window needs to stay in sync with the main window.

## `AllowedWebPageOpener` is one type, not two

The plan describes Website Helper's `wix.com` allowlist and General Helper's "any https site, shown
and clicked, never silent" policy as separate items. Both reduce to the same allow/deny check — "is
this https, and (optionally) does the host match an allowlist" — so one `AllowedWebPageOpener`
serves both: `allowedHostSuffixes: ["wix.com"]` for Website Helper, `allowedHostSuffixes: nil` (any
host) for General Helper. The suffix check requires a leading dot (`host == suffix ||
host.hasSuffix(".\(suffix)")`), which is what actually defeats look-alike domains like
`wix.com.evil.example` and `evilwix.com` — tested directly.

## `MarkdownPlanImporter`: a generic recursive walk, not list-type-specific code

Per `Docs/Decisions/Package-Choices.md`, this uses `swift-markdown`'s `Document`/`Markup` tree
directly. Rather than special-casing `UnorderedList`/`OrderedList`, the importer walks every node's
`children` recursively and reacts only to `Heading` (starts a new section) and `ListItem` (a step, if
`listItem.checkbox != nil` — GFM task-list syntax, which `swift-markdown` recognizes automatically via
`cmark_gfm_core_extensions_ensure_registered()`, confirmed by reading
`CommonMarkConverter.swift` directly). Walking generically, rather than only looking at a list's
direct children, is what makes nested task lists under a list item work without extra code — the
recursive call just keeps descending through whatever markup it finds.

**Real bug found and fixed while writing tests:** the first draft appended every parsed step with
`WebsitePlanStep`'s default `isComplete: false`, never actually reading `listItem.checkbox`'s
`.checked`/`.unchecked` state. Every imported step came back unticked regardless of `- [x]` vs.
`- [ ]` in the source file. Caught by `MarkdownPlanImporterTests.parsesHeadingsAndTaskListItemsIntoSectionsAndSteps`,
which asserts on a step known to be `- [x]`. Fixed by passing `isComplete: checkbox == .checked`
explicitly.

## Stable plan ID: `CryptoKit`, not `Hasher`

The plan calls for "a hash of the imported file's content plus import date" as the plan ID, stored
and looked up across app launches. Swift's built-in `Hasher` is deliberately randomized per process
launch (a security property, not a bug) — using it here would mean the "same" plan gets a different
ID every time the app restarts, breaking the exact persistence the plan asks for. `CryptoKit`'s
`SHA256.hash(data:)` is used instead: built into macOS (no package dependency needed, unlike the
`swift-crypto` SPM package already listed in the plan's dependencies table for cross-platform code),
deterministic, and hex-encoded into the ID string. Tested directly: same content + date → same ID;
different content → different ID.

## Plan model keeps tick state on the step itself, like `InstallStep`

`WebsitePlanStep.isComplete` is a mutable property on the step (default `false`), not tracked in a
side table keyed by step ID. This mirrors `InstallStep.state` (Phase 1) rather than introducing a new
pattern — `WebsitePlanProgressStore` persists the whole `WebsitePlan` tree (sections, steps, tick
state, current step) as one JSON-encoded `UserDefaults` value per plan ID, keeping every retained
plan's full content available for redisplay without needing the original `.md` file again.

## Touched-file coverage

All new non-view logic clears 90%: `AssistantMode.swift`, `WebsitePlan.swift`,
`MarkdownPlanImporter.swift`, `WixGuidanceSession.swift`, `GeneralHelperSession.swift` are 100%;
`AllowedWebPageOpener.swift` and `WebsitePlanProgressStore.swift` are 95–98%. `AssistantModeSelector.swift`
and `WebsitePlanHistoryView.swift` are 0%, for the same reason Phase 3 documented for
`SplashScreenView`/`InstallProgressConsoleView`: `xcodebuild test` boots the real app as test host,
and these two views aren't hosted anywhere in it yet (that's Phase 8). Not a regression — there was
nothing to host them in before this phase, either. 127 tests passing total.
