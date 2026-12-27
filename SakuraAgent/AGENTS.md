## 5. Project Structure

```
SakuraAgent/
├── Docs/
│   ├── Architecture/             ← this plan
│   └── Decisions/                ← package choices, architecture notes
├── Contents/
│   ├── Features/
│   │   ├── ServiceStartup/       ← Ollama and model checks, update check, install console
│   │   ├── OllamaRuntime/        ← built-in Ollama: verified download, per-user server, shared models folder
│   │   ├── ModelRouting/         ← router + manual override
│   │   ├── ModeRouting/          ← auto mode detection + last-used-mode persistence
│   │   ├── Language/             ← detection, selector, bilingual title
│   │   ├── WebsiteHelper/        ← Wix guidance, plan import, page opener
│   │   ├── GeneralHelper/        ← everyday computer-task guidance
│   │   ├── FloatingChecklist/    ← always-on-top panel, hover guidance cards
│   │   ├── WebSearch/            ← search providers, coordinator, result sanitizing
│   │   └── HomeworkHelper/       ← Socratic guide + answer checker
│   ├── Models/                   ← data types (modes, routing decisions, plan items)
│   ├── Utilities/                ← process runner, logging
│   └── Views/                    ← shared views (mode dropdown, language picker, title)
├── Resources/                    ← assets, Localizable.xcstrings
├── Tests/                        ← mirrors Sources/
└── Scripts/                      ← build, test, package
```

# Coding standards

1. **mandatory** all file, class, variable, and function names must be descriptive for their functions.
  - exception: common language conventions like: for (i=0,i>1,i++)
2. document inline what the code is suppsed to do.
3. whenver possible, community pacakges should be searched and used over writing your own version.
4. when executing a planning document, make sure to check off all the pieces that have been done in a checklist as you are coding.
5. always make tests for any code you touch.  90% coverage
6. when setting up a project make sure that the build, tests, and pacakge are included in the plan.
7. **mandatory** never call a deprecated API. Replace it with the current non-deprecated option, even if that requires extra conversion code (e.g. copying between incompatible buffer/data types). Only leave a deprecated call in place if no non-deprecated replacement exists at all, and document why directly above the call.
8. **mandatory** after every build, check the project's issues (Xcode's Issue Navigator, e.g. `XcodeListNavigatorIssues` at warning severity, not just the build result) and fix every warning and error in this project's code before moving on. A build that "succeeds" with warnings is not done. Warnings that come from third-party packages are the exception: report them, don't edit the package.
9. **mandatory** user-visible text built in code uses `appString("…")`, never `String(localized:)`. `appString` looks the string up in the app's chosen language (see `AppLanguage`) and lets SwiftUI refresh the view when that language changes, so the whole interface switches live. SwiftUI's own `Text("…")`/`Label("…")` literals already follow it through `.interfaceLocale()` on each window. Add every new string to `Resources/Localizable.xcstrings` with a Japanese translation.

# planning standards

1. all plans should have a header with the descriptive title, status of the plan, and a checklist of items in the plan
2. all plans should have a summary, objective, and phase implmentation planned out.
3. all plans should be sorted into folders under the Doc/** folders.

# Adding a supported language

1. **mandatory** add the new case to `SupportedLanguage` (`Contents/Features/Language/LanguagePreferenceStore.swift`). It's `CaseIterable` and switched over exhaustively in ~15 files (`HomeworkAnswerChecker`, `HomeworkHelperSession`, `HomeworkGuardrailFilter`, `GeneralHelperSession`, `WixGuidanceSession`, `EnsembleVerifier`/`EnsembleReplyReviewer`/`StatedAnswerExtractor`/`MathExpressionExtractor`, `StepGuidanceGenerator`/`ChecklistQuickAskResponder`, `SearchResultSanitizer`, `WebSearchQueryPolicy`, `ChatRuntimeCoordinator`, `InputLanguageDetector`, `VoiceInputCoordinator`) — the compiler will fail every one of them until a real case is handled. Write actual translated text for each; never a placeholder or an English fallback.
2. **mandatory** `InputLanguageDetector` restricts `NLLanguageRecognizer` to a fixed hint list — add the new language there or auto-detection will never resolve to it.
3. **mandatory** `VoiceInputCoordinator` maps `SupportedLanguage` to an `SFSpeechRecognizer` `Locale` (e.g. `ja-JP`) — add the mapping or voice input for that language throws `recognizerUnavailable`.
4. add the new language's strings to `Resources/Localizable.xcstrings`.
5. add the language to `LanguageSelectorView` (and any other picker listing `SupportedLanguage.allCases`).
6. `BilingualTitleFadeViewModel` cycles over whatever languages appear in its `titles: [SupportedLanguage: String]` dictionary, in `SupportedLanguage.allCases` order (`orderedLanguages`) — add the new language's title to the dictionaries passed at `BilingualTitleFadeViewModel()`'s call sites (`ContentView`, `SplashScreenView`) and the cross-fade/Reduce-Motion-stacked view picks it up with no further changes.
7. `KanjiGradeLevelStore`/`Kyoikukanji*` are Japanese-specific infrastructure, not part of the generic language system — leave them alone unless the new language is Japanese-related.
8. add tests for every switch/mapping touched (coding standard 5: 90% coverage). `Docs/Decisions/Phase3-Language-And-Localization.md` documents how the first two languages were wired in — follow the same shape.

# Adding a new LLM / model

This app talks to **Ollama first**, deliberately — `ChatRuntimeCoordinator` calls `ManifoldKit.quickStart(backends: [OllamaBackends.self], includeDefaultBackends: false, ...)`, and `Docs/Decisions/Phase8-Main-UI-Integration.md` explains why, even though ManifoldKit itself also ships OpenAI/Claude/LM Studio backends. "Adding an LLM" means different things depending on what's actually being added — don't conflate them.

**Adding a new Ollama model (the normal case):**
1. add it to `Resources/RequiredModelManifest.json` (`required: true` only if the app can't function without it — this drives the startup install/pull flow).
2. add it to `Resources/ModelCapabilityCatalog.json` with its `strengths` (from the fixed `ModelStrength` set: `general`, `reasoning`, `code`, `japanese`, `smallFast`, `vision`) and `isRouterCandidate` — this is what `LocalModelRouter` shows the router model and what mode defaults match against.
3. if it should be a mode's default, update that mode's `defaultModelName` in `Contents/Models/AssistantMode.swift`.
4. if a feature needs its own fixed model rather than a router-selected one (e.g. `HomeworkAnswerChecker`'s checker model, `EnsembleVerifier`'s reviewer), wire the name through that feature's existing config/init — don't add a new global.
5. update/add tests — `ModelCapabilityCatalogTests`, `AssistantModeTests`, and the router accuracy evaluation in `Docs/Decisions/Phase9-Router-Evaluation-And-Performance.md` are the existing precedent for what counts as covered.

**Adding a new network inference client (a new Ollama call site for a feature):** every non-main-chat feature that calls Ollama (router, step guidance, quick-ask, homework checker, ensemble review, chat-trigger suggestions, text transforms, math extraction, …) follows the same shape — don't invent a new one.
1. define a narrow protocol for exactly what the feature needs (e.g. `StepGuidanceInferenceClient`) so the feature's own logic stays testable behind a fake.
2. implement the real version as `Ollama<Feature>InferenceClient`, **in its own file**, calling through the shared `OllamaOneShotChatClient` (`Contents/Utilities/OllamaOneShotChatClient.swift`) or `OllamaHTTPTransport` directly for streaming.
3. never put the real network client in the same file as the feature's tested logic — bundling them drags that file's coverage below the 90% gate. This project already made and fixed that mistake twice (Phase 5, Phase 9); don't reintroduce it.

Cloud members are discuraged (visual and dismiss buttons), but can be put into a pannel along with the local llms. it must have warnings and visual indicators for their use, but allowing the connectors to be set.  the user must be able to be warned of what they are sending and have visual indicators that cloud providers are in the mix. 

## Build options (versions)

Features are grouped into versions in `BuildFeatures/vN.features`; the default build includes all of
them. `SakuraAgent/Scripts/build.sh --version N` builds versions 1...N plus anything they `requires`.
When you add a feature or a new file to a feature:

- Put the feature's code in its own folder and list it, its resources and its test files under
  `exclude-dir` lines in the feature's block (folders relative to the repo root; the script excludes
  the file names inside them, so names must be unique, and every test for the feature lives in the
  feature's test folder, e.g. `SakuraAgentTests/Music`).
- Wrap code outside the feature that uses it in `#if !NO_<FLAG>` ... `#endif`.
- Run `Scripts/build-features.sh --check`, then build both the default and `--version <lower>`.

See "Build options" in `README.md` for the file format.
