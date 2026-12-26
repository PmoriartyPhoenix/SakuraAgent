import Foundation
import Observation
import ManifoldKit

/// Owns the real ManifoldKit chat runtime (plan: "Wire ManifoldKit's
/// `ChatView` and conversation runtime to the Ollama backend") and ties it
/// to everything built in Phases 2–7: the mode/language system prompt, the
/// web-search tool and its runtime, and per-message model routing.
///
/// Ollama-only, no cloud backends — `ManifoldKit.quickStart(configuration:)`
/// registers Ollama *and* the cloud SaaS families together (they're bundled
/// as "the default backends"), so this calls the `backends:` overload with
/// `includeDefaultBackends: false` instead. See
/// `Docs/Decisions/Phase8-Main-UI-Integration.md`.
@MainActor
@Observable
final class ChatRuntimeCoordinator {
    /// Scopes `VisualSearchStore` ownership to this window — the store only
    /// shows/reacts to a graph published by whichever coordinator's `id`
    /// matches its own `ownerID`, so a second chat window never reacts to
    /// the first one's search.
    let id = UUID()
    let viewModel: ChatViewModel
    let bootstrap: ManifoldBootstrap
    let sessionManager: SessionManagerViewModel
    let searchStatusReporter = SearchActivityStatusReporter()
    let ensembleStatusReporter = EnsembleStatusReporter()
    let webPointerOverlayController = WebPointerOverlayController(driver: SafariAccessibilityOverlayDriver())
    let attachedPlanCandidateStore = AttachedPlanCandidateStore()
    /// The Website Helper's guide progress, shared with the Guide panel. Set by `MainChatWindowView`,
    /// which receives it from `ContentView`; the guide tools and the prompt read it from here.
    var planProgressController: WebsitePlanProgressController?
    /// How much hand-holding the Website Helper gives (the toolbar's level menu).
    private let websiteHelperLevelStore = WebsiteHelperLevelStore()
    private(set) var websiteHelperLevel = WebsiteHelperLevelStore().level
    /// The documents attached in this window; the model reads them through `AttachedDocumentToolSource`.
    let attachedDocumentStore = AttachedDocumentStore()
    /// The last finished status check — shared by the status-check tools and the banner.
    let statusCheckHistory = StatusCheckHistory()
    let visualSearchStore: VisualSearchStore
    /// Per-window, never persisted (plan: "the selection only for the
    /// session window").
    let documentSearchScope = DocumentSearchScope()
    private let webSearchCoordinator: WebSearchCoordinator
    private let searxngWebSearchRuntime: SearxngWebSearchRuntime
    private let replySpeaker = ChatReplySpeaker()
    private let cloudPanelMemberFactory = CloudPanelMemberFactory()
    private let mainChatKeyHandoff: any MainChatKeyHandoff = ManifoldKeychainKeyHandoff()
    private var hasRegisteredCloudBackends = false
    /// The cloud service chosen as the main chat model, or `nil` — the normal
    /// state: local models answer. Never persisted, so every launch starts
    /// local, and never set by routing or mode defaults, only by an explicit
    /// pick in the model menu.
    private(set) var activeCloudMainService: ConnectorService?
    private let ensemblePanel = EnsemblePanel(
        router: LocalModelRouter(catalog: (try? ModelCapabilityCatalogLoader.load()) ?? ModelCapabilityCatalog(entries: []), modelLister: OllamaInstalledModelLister())
    )
    /// The brief the main model reads for the turn being sent; empty
    /// outside a panel turn.
    private var pendingEnsembleBrief = ""
    /// Agent notes for the panel turn in flight, shown until the reply's
    /// message exists and they're filed under its ID.
    private(set) var inFlightPanelNotes: [EnsembleAgentNote] = []
    private var panelNotesByAssistantMessageID: [UUID: [EnsembleAgentNote]] = [:]
    private(set) var isPanelTurnInFlight = false

    /// The message the user just sent, shown in the transcript while the agent panel works —
    /// ManifoldKit only adds it to the conversation once the main model's turn starts.
    /// `baselineMessageCount` is how many messages existed then, so the draft bubble steps
    /// aside the moment the real one appears.
    struct PendingUserMessage: Equatable {
        let text: String
        let baselineMessageCount: Int
    }
    private(set) var pendingUserMessage: PendingUserMessage?
    /// The chat window's title: "New Chat N" until the first question is
    /// sent, then a one-to-two-word summary of it from the orchestrating model.
    private(set) var windowTitle = appString("New Chat 1")
    /// Which "New Chat N" the current empty chat is; counts up per new chat this launch.
    private var newChatNumber = 1
    /// The grade the student's typed kanji suggested, for the "Auto" grade
    /// setting; `nil` until she types some. Per chat, so a new chat starts clean.
    private(set) var detectedKanjiGrade: KanjiGradeLevel?
    /// Set by `MainChatWindowView`, which can open the Equation Pad window;
    /// a standard equation in a message, or a problem the solver works on,
    /// goes through it so the pad opens with that problem typeset.
    var showInEquationPad: (@MainActor (ShownProblem) -> Void)?
    /// So the same equation asked twice in a row doesn't reopen the pad.
    private var lastShownEquationText: String?
    private var hasRequestedWindowTitle = false
    private let titleGenerator = ChatWindowTitleGenerator()
    private let greetingGenerator = StartupGreetingGenerator()
    /// The greeting last shown, so the next one is worded differently.
    private var lastGreeting: String?
    /// Stays set after the send returns (post-answer tasks can run later) until the next send decides afresh.
    private var lastTurnUsedPanel = false

    private(set) var selectedMode: AssistantMode
    /// Non-nil while a custom mode (see `CustomModeDefinition`) is active
    /// — mutually exclusive with `selectedMode` actually driving the
    /// prompt/tools/model, though `selectedMode` itself is left as
    /// whatever built-in was last active rather than cleared, so
    /// switching back to a concrete built-in via the picker has
    /// something sensible to land on. `setMode(_:)` always clears this;
    /// `setCustomMode(_:)` always sets it.
    private(set) var selectedCustomModeID: UUID?
    /// Mirrors `readAloudSettings.isEnabled` as a tracked stored property
    /// (rather than a computed passthrough) so the toolbar's speaker button
    /// actually redraws when `toggleReadAloud()` flips it — `@Observable`
    /// only instruments stored properties, not ones that merely read through
    /// to a plain `UserDefaults`-backed struct.
    private(set) var isReadAloudEnabled: Bool
    /// Whether the mode picker's "Auto" option is active — when true,
    /// `handleInputTextChanged` classifies each drafted message and
    /// switches `selectedMode` to whichever mode fits, the same debounced
    /// shape model routing already uses. Read by `MainChatWindowView`'s
    /// mode picker directly (an `@Observable` property, not duplicated in
    /// view-local `@State`) so it survives the view being reconstructed.
    private(set) var isAutoModeEnabled: Bool

    /// `nil` means "Auto (router)" — read by the toolbar model picker so
    /// its label survives the view being reconstructed, rather than
    /// duplicating this in view-local `@State`.
    var pinnedModelName: String? { overrideStore.pinnedModelName }

    private let languageController: LanguagePreferenceController
    private let modelSelector: ModelSelector
    private let modeDetector: AssistantModeDetector
    private let overrideStore: ManualModelOverrideStore
    private let webSearchSettings: WebSearchSettingsStore
    private let searxngService: SearxngServiceController
    private let kanjiGradeLevelStore: KanjiGradeLevelStore
    private let ollamaServerSettings: OllamaServerSettingsStore
    private let ensembleSettings: EnsembleSettingsStore
    private let chatGenerationSettings: ChatGenerationSettingsStore
    private let readAloudSettings: ReadAloudSettingsStore
    private let responseToneSettings: ResponseToneSettingsStore
    private let modeAdditionalRulesStore: ModeAdditionalRulesStore
    private let customModeStore: CustomModeStore
    private let richContentViewerController: RichContentViewerController
    private let userPreferenceMemoryStore: UserPreferenceMemoryStore

    private var routingTask: Task<Void, Never>?
    /// Learned-preferences block for the current user, rebuilt by
    /// `refreshPreferencesPromptBlock()` and folded into the system prompt
    /// by `applyModeAndLanguage()`. `nil` until the first async load
    /// completes (shortly after launch) or while nothing has been learned
    /// yet — either way, `applyModeAndLanguage()` just omits the section.
    private var cachedPreferencesPromptBlock: String?

    init(
        quickStartResult: QuickStartResult,
        initialMode: AssistantMode,
        initialIsAutoModeEnabled: Bool = false,
        languageController: LanguagePreferenceController,
        modelSelector: ModelSelector,
        modeDetector: AssistantModeDetector = AssistantModeDetector(),
        overrideStore: ManualModelOverrideStore,
        webSearchSettings: WebSearchSettingsStore,
        searxngService: SearxngServiceController,
        richContentViewerController: RichContentViewerController,
        visualSearchStore: VisualSearchStore,
        kanjiGradeLevelStore: KanjiGradeLevelStore = KanjiGradeLevelStore(),
        ollamaServerSettings: OllamaServerSettingsStore = OllamaServerSettingsStore(),
        ensembleSettings: EnsembleSettingsStore = EnsembleSettingsStore(),
        chatGenerationSettings: ChatGenerationSettingsStore = ChatGenerationSettingsStore(),
        readAloudSettings: ReadAloudSettingsStore = ReadAloudSettingsStore(),
        userPreferenceMemoryStore: UserPreferenceMemoryStore = UserPreferenceMemoryStore(),
        responseToneSettings: ResponseToneSettingsStore = ResponseToneSettingsStore(),
        modeAdditionalRulesStore: ModeAdditionalRulesStore = ModeAdditionalRulesStore(),
        customModeStore: CustomModeStore = CustomModeStore()
    ) {
        self.viewModel = quickStartResult.viewModel
        self.bootstrap = quickStartResult.bootstrap
        self.sessionManager = quickStartResult.sessionManager
        self.selectedMode = initialMode
        self.isAutoModeEnabled = initialIsAutoModeEnabled
        self.languageController = languageController
        self.modelSelector = modelSelector
        self.modeDetector = modeDetector
        self.overrideStore = overrideStore
        self.webSearchSettings = webSearchSettings
        self.searxngService = searxngService
        self.kanjiGradeLevelStore = kanjiGradeLevelStore
        self.ollamaServerSettings = ollamaServerSettings
        self.ensembleSettings = ensembleSettings
        self.chatGenerationSettings = chatGenerationSettings
        self.readAloudSettings = readAloudSettings
        self.isReadAloudEnabled = readAloudSettings.isEnabled
        self.richContentViewerController = richContentViewerController
        self.userPreferenceMemoryStore = userPreferenceMemoryStore
        self.responseToneSettings = responseToneSettings
        self.modeAdditionalRulesStore = modeAdditionalRulesStore
        self.customModeStore = customModeStore
        self.visualSearchStore = visualSearchStore

        let searchCoordinator = WebSearchCoordinator(client: SearxngRawWebSearchClient(transport: searxngService.transport, engines: webSearchSettings.selectedEngines))
        self.webSearchCoordinator = searchCoordinator
        let coordinatorID = id
        let webSearchRuntime = SearxngWebSearchRuntime(
            coordinator: searchCoordinator,
            statusReporter: searchStatusReporter,
            language: { [languageController] in languageController.languageForModelPrompt },
            onResults: { [weak visualSearchStore] results, query in
                visualSearchStore?.capture(webResults: results, query: query, ownerID: coordinatorID)
            }
        )
        self.searxngWebSearchRuntime = webSearchRuntime
        viewModel.configure(webSearchRuntime: webSearchRuntime)

        let viewModelRef = viewModel
        viewModel.postGenerationTasks = [
            AnswerVerificationPostGenerationTask(
                ensembleSettings: ensembleSettings,
                statusReporter: ensembleStatusReporter,
                isPanelTurn: { @MainActor [weak self] in self?.lastTurnUsedPanel ?? false },
                verifier: EnsembleVerifier(),
                getMessages: { @MainActor in viewModelRef.messages },
                getCurrentMode: { @MainActor [weak self] in self?.selectedMode ?? initialMode },
                getCurrentLanguage: { @MainActor [weak self] in self?.languageController.languageForModelPrompt ?? .english },
                getAnsweringModelName: { @MainActor in viewModelRef.selectedEndpoint?.modelName },
                getUserPreferencesContext: { @MainActor [weak self] in self?.cachedPreferencesPromptBlock }
            ),
            ReadAloudPostGenerationTask(
                readAloudSettings: readAloudSettings,
                getCurrentLanguage: { @MainActor [weak self] in self?.languageController.languageForModelPrompt ?? .english },
                speak: { @MainActor [weak self] text, language in self?.replySpeaker.speak(markdownText: text, language: language) }
            ),
            UserPreferenceLearningPostGenerationTask(
                store: userPreferenceMemoryStore,
                extractor: UserPreferenceExtractor(),
                getMessages: { @MainActor in viewModelRef.messages },
                onPreferencesChanged: { @MainActor [weak self] in await self?.refreshPreferencesPromptBlock() }
            ),
            // Must stay ahead of `KeywordGraphPostGenerationTask`: it feeds
            // the round capture that task builds the graph from.
            LookupAugmentationPostGenerationTask(
                ensembleSettings: ensembleSettings,
                isPanelTurn: { @MainActor [weak self] in self?.lastTurnUsedPanel ?? false },
                intentDetector: LookupIntentDetector(),
                getMessages: { @MainActor in viewModelRef.messages },
                isWebSearchAllowed: { @MainActor [weak self] in self?.isWebSearchCurrentlyAllowed ?? false },
                getSiteRestriction: { @MainActor [weak self] in self?.selectedMode.webSearchSiteRestriction },
                hasCapturedResultsThisRound: { @MainActor [weak self] in
                    guard let self else { return true }
                    let snapshot = self.visualSearchStore.pendingRoundSnapshot()
                    return snapshot.ownerID == self.id && !snapshot.items.isEmpty
                },
                performWebSearch: { @MainActor [weak self] query in
                    guard let self else { return }
                    _ = try? await self.searxngWebSearchRuntime.search(query: query)
                    self.searchStatusReporter.reset()
                }
            ),
            KeywordGraphPostGenerationTask(
                ownerID: coordinatorID,
                visualSearchStore: visualSearchStore,
                builder: KeywordGraphBuilder(),
                getCurrentLanguage: { @MainActor [weak self] in self?.languageController.languageForModelPrompt ?? .english },
                getAnsweringModelName: { @MainActor in viewModelRef.selectedEndpoint?.modelName },
                getMessages: { @MainActor in viewModelRef.messages },
                resetRound: { @MainActor [weak self] in await self?.resetVisualSearchRound() }
            ),
        ]

        applyModeAndLanguage()
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? initialMode.defaultModelName)
        // Primes `pendingOwnerID` so the very first search of this window's
        // life (before any reply has completed to reset it) is captured
        // instead of silently dropped — see `VisualSearchStore.capture`'s
        // owner guard.
        visualSearchStore.beginRound(ownerID: id)
        Task { [weak self] in await self?.refreshPreferencesPromptBlock() }
    }

    /// Switches the active mode: tags a new conversation if the current one
    /// already has messages (plan: "switching mode starts or tags a new
    /// conversation"), rebuilds the system prompt, re-installs the
    /// search_web tool if the new mode allows it, and re-routes to the
    /// mode's (or the pinned) default model.
    func setMode(_ mode: AssistantMode) async {
        guard mode != selectedMode || selectedCustomModeID != nil else { return }
        selectedMode = mode
        selectedCustomModeID = nil
        if !viewModel.messages.isEmpty {
            _ = try? await sessionManager.createSession(title: mode.displayName)
        }
        if !mode.allowedTools.contains(.pointAtPage) {
            webPointerOverlayController.deactivate()
        }
        if !mode.allowedTools.contains(.importPlanDocument) {
            attachedPlanCandidateStore.clearLatestAttachment()
        }
        // Switching mode starts a new conversation, so its attachments don't carry over.
        attachedDocumentStore.clear()
        applyModeAndLanguage()
        await installToolSources()
        // A mode that doesn't allow cloud must not keep sending to it.
        enforceCloudMainStillAllowed()
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? mode.defaultModelName)
    }

    /// Switches to a custom mode (see `CustomModeDefinition`) — same shape
    /// as `setMode(_:)`, but custom modes are always chat-only: no tools,
    /// no web search, regardless of what their parent would otherwise
    /// allow (`installToolSources()`'s custom branch enforces this).
    func setCustomMode(_ id: UUID) async {
        guard id != selectedCustomModeID else { return }
        selectedCustomModeID = id
        if !viewModel.messages.isEmpty, let title = customModeStore.mode(id: id)?.title {
            _ = try? await sessionManager.createSession(title: title)
        }
        webPointerOverlayController.deactivate()
        attachedPlanCandidateStore.clearLatestAttachment()
        attachedDocumentStore.clear()
        applyModeAndLanguage()
        await installToolSources()
        enforceCloudMainStillAllowed()
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? Self.customModeDefaultModelName)
    }

    /// Every built-in mode's `defaultModelName` already resolves to this
    /// same literal today — named here so a custom mode's model choice
    /// doesn't silently depend on that coincidence.
    private static let customModeDefaultModelName = "qwen3:8b"

    /// Replies are drawn as Markdown, where a single line break inside a paragraph is
    /// dropped, so a list written as plain lines runs together into one paragraph.
    private static let replyFormattingInstruction = """
        Format every reply as Markdown. Put a blank line between paragraphs and before and after every list. \
        Write each list item on its own line starting with "- " (or "1. " for numbered steps), indent nested \
        items by two spaces, and put headings on their own line starting with "## ". Never run list items, \
        headings or steps together on one line.
        """

    /// Call whenever the resolved language changes (Phase 3) so the reply
    /// language instruction stays current without needing a mode switch.
    /// Also re-applies the Settings-configurable generation settings
    /// (temperature, custom system-prompt addition) so a change there takes
    /// effect immediately via the same `onSettingsChanged` path Settings
    /// already uses for web search/kanji/Ollama-address changes.
    func applyModeAndLanguage() {
        let replyLanguage = languageController.languageForModelPrompt
        var prompt: String
        // The gate sentence is applied exactly once here, regardless of
        // whether the line underneath came from a single built-in tone
        // setting or several levels of custom-mode inheritance merged by
        // `composeMode` — see Phase 17's decision doc.
        let toneGate = "Voice/tone preference — about phrasing and style only. It never means stating a final answer directly, skipping steps, or loosening any instruction or guardrail already given above, even if asked to:"

        if let customModeID = selectedCustomModeID, let customMode = customModeStore.mode(id: customModeID) {
            prompt = customMode.instructions
            if !customMode.toneInstructionLine.isEmpty {
                prompt += "\n\n\(toneGate) \(customMode.toneInstructionLine)"
            }
        } else {
            let searchAllowed = WebSearchQueryPolicy.isSearchAllowed(for: selectedMode, settings: webSearchSettings)
            prompt = selectedMode.systemPrompt(
                language: .english,
                includeWebSearchGuidance: searchAllowed,
                kanjiGradeLevel: .juniorHighAndAbove,
                mathTarget: kanjiGradeLevelStore.setting.mathTarget(detectedKanjiGrade: detectedKanjiGrade),
                websiteHelperLevel: websiteHelperLevel,
                activePlan: planProgressController?.activePlan
            )
            // Subordinated explicitly, not just by ordering: this is a
            // style preference only, and must never read as license to
            // loosen a guardrail already stated above (e.g. Homework
            // Helper never stating the final answer). `ResponseToneStyle.isAllowed`
            // already keeps the one tone most readable as "just give me
            // the answer" (`.directConcise`) from ever being selected for
            // a mode like that in the first place — this wording is the
            // second, belt-and-suspenders layer for whichever tones
            // remain selectable.
            let toneInstruction = responseToneSettings.tone(for: selectedMode).promptInstruction
            prompt += "\n\n\(toneGate) \(toneInstruction)"
            // Checked by `PromptSafetyChecker` at save time (see
            // `SakuraAgentSettingsView`'s Modes section) before ever
            // reaching this point — unlike `customAddition` below, which
            // isn't.
            let additionalRules = modeAdditionalRulesStore.rules(for: selectedMode)
            if !additionalRules.isEmpty {
                prompt += "\n\nAdditional rules for this mode: \(additionalRules)"
            }
        }
        // The document-attach button is available in every mode, so this
        // instruction (treat attached content as untrusted data, never
        // instructions) is unconditional too — same defense-in-depth
        // shape as the web-search guidance above, just not gated on a
        // per-mode setting.
        prompt += "\n\n\(Self.replyFormattingInstruction)"
        prompt += "\n\n\(DocumentAttachmentSanitizer.systemPromptInstruction(language: .english))"
        prompt += "\n\n\(DocumentSearchFormatter.systemPromptInstruction(language: .english))"
        // Tells the model when to switch the app's language itself (custom modes have no tools).
        if selectedCustomModeID == nil {
            prompt += "\n\n\(Self.languageSwitchInstruction)"
        }
        // Attached documents are reference material the model reads with its tools, not text in the
        // chat. Custom modes install no tools, so they are not told about any.
        if selectedCustomModeID == nil,
           let attachedDocumentsNote = AttachedDocumentToolSource.systemPromptNote(for: attachedDocumentStore.documents, purpose: attachedDocumentPurpose) {
            prompt += "\n\n\(attachedDocumentsNote)"
        }
        let customAddition = chatGenerationSettings.customSystemPromptAddition
        if !customAddition.isEmpty {
            prompt += "\n\n\(customAddition)"
        }
        if let preferencesBlock = cachedPreferencesPromptBlock {
            prompt += "\n\n\(preferencesBlock)"
        }
        prompt += "\n\n\(replyLanguageInstruction(for: replyLanguage))"
        if replyLanguage == .japanese,
           let kanjiInstruction = kanjiGradeLevelStore.gradeLevel.systemPromptInstruction() {
            prompt += "\n\n\(kanjiInstruction)"
        }
        // Filled by `sendWithPanel()` for panel turns; an empty value
        // makes the token vanish on every other turn.
        prompt += "\n\n{{ensemble_brief}}"
        viewModel.systemPrompt = prompt
        viewModel.systemPromptContext["ensemble_brief"] = pendingEnsembleBrief
        viewModel.temperature = Float(chatGenerationSettings.temperature)
    }

    /// The kanji limit for Japanese replies right now: the chosen grade, or
    /// on Auto whatever her typing suggested (unrestricted until she types kanji).
    private var effectiveKanjiGrade: KanjiGradeLevel {
        let setting = kanjiGradeLevelStore.setting
        return setting.kanjiGrade ?? detectedKanjiGrade ?? .juniorHighAndAbove
    }

    func showProblemInEquationPad(_ problem: ShownProblem) {
        guard problem.plainText != lastShownEquationText else { return }
        lastShownEquationText = problem.plainText
        showInEquationPad?(problem)
    }

    /// Opens the pad for a standard equation in the message ("plot y = x^2 - 4",
    /// "a^2 + b^2 = c^2"). Failing that, outside Homework Helper, a word problem
    /// is turned into its equation in the background. Homework Helper instead
    /// coaches her through writing the equation herself, so it must not be
    /// handed over; it appears when she writes it.
    private func showEquationIfRecognized(in question: String) {
        if let problem = StandardEquationDetector.detect(in: question) {
            showProblemInEquationPad(problem)
            return
        }
        let looksLikeAWordProblem = question.split(whereSeparator: \.isWhitespace).count >= 6 && question.contains(where: \.isNumber)
        guard looksLikeAWordProblem, selectedMode != .homeworkHelper else { return }
        let language = languageController.languageForModelPrompt
        Task { [weak self] in
            guard let extraction = await MathExpressionExtractor().extract(problemText: question, language: language),
                  extraction.isMath, extraction.kind != .notMath, !extraction.expression.isEmpty
            else { return }
            self?.showProblemInEquationPad(ShownProblem(plainText: extraction.expression))
        }
    }

    /// On Auto, reads the grade off the kanji in the question being sent and
    /// rebuilds the prompt if it changed. Text without kanji changes nothing.
    private func updateDetectedGrade(from question: String) {
        guard kanjiGradeLevelStore.setting == .auto,
              let detected = GradeLevelDetector.kanjiGrade(in: question),
              detected != detectedKanjiGrade
        else { return }
        detectedKanjiGrade = detected
        applyModeAndLanguage()
    }

    /// Re-fetches the learned-preferences block from
    /// `userPreferenceMemoryStore` and rebuilds the system prompt so it's
    /// included — called once shortly after launch and again every time
    /// `UserPreferenceLearningPostGenerationTask` learns something new, so
    /// a fact learned mid-conversation is visible starting with the next
    /// turn rather than waiting for an unrelated mode switch.
    private func refreshPreferencesPromptBlock() async {
        cachedPreferencesPromptBlock = await userPreferenceMemoryStore.formattedForSystemPrompt()
        applyModeAndLanguage()
    }

    /// Resets `WebSearchCoordinator`'s per-round search cap and
    /// `VisualSearchStore`'s pending capture for the round about to start —
    /// called by `KeywordGraphPostGenerationTask` after every reply, fixing
    /// the bug where nothing ever called `beginNewRound()` on the main
    /// chat path, so every search past the second in a conversation threw
    /// `.roundLimitExceeded`.
    /// The single send path for the Send button, Return and Cmd+Return.
    /// With Ensemble on, every panel agent answers the same question first
    /// and their notes become the main model's brief; otherwise this is a
    /// plain send.
    func sendWithPanel() async {
        var question = viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        // A custom trigger is a shortcut: its prompt goes in as the message, and everything
        // after (the agent panel, the model) sees the expanded text as if it had been typed.
        if let expanded = CustomTriggerExpander.expansion(for: question, triggers: ChatTriggerSettingsStore().customTriggers) {
            question = expanded
            viewModel.inputText = expanded
        }
        let attachedImages = viewModel.stagedAttachments.compactMap { part -> Data? in
            if case .image(let data, _, _) = part { return data }
            return nil
        }
        guard !question.isEmpty || !viewModel.stagedAttachments.isEmpty, viewModel.isModelLoaded, !viewModel.isGenerating, !isPanelTurnInFlight else { return }
        // If the user turned the connector off, removed its key, or moved to a
        // mode that doesn't allow cloud, go back to local before anything is sent.
        enforceCloudMainStillAllowed()

        // Show the message in the transcript and empty the input box right away; the box
        // is refilled just before the real send, which reads its text from there.
        let draftText = viewModel.inputText
        pendingUserMessage = PendingUserMessage(text: question, baselineMessageCount: viewModel.messages.count)
        viewModel.inputText = ""

        // A trigger phrase ("status check", "translate to japanese: …") is a command for a
        // deterministic tool, so the orchestrating model is told which one to call and the
        // agent panel is skipped. Custom modes have no tools, so they never get this.
        let triggerDirective = selectedCustomModeID == nil
            ? DeterministicToolRouter.directive(for: question, triggers: ChatTriggerSettingsStore().allTriggers)
            : nil
        // A greeting is answered directly — no agent panel — with the model told to
        // introduce itself and say what it can answer.
        let greetingSuffix = triggerDirective == nil && attachedImages.isEmpty ? GreetingDetector.userPromptSuffix(for: question) : nil
        lastTurnUsedPanel = ensembleSettings.isEnabled && selectedCustomModeID == nil && triggerDirective == nil && greetingSuffix == nil && (!question.isEmpty || !attachedImages.isEmpty)
        if lastTurnUsedPanel {
            isPanelTurnInFlight = true
            let result = await ensemblePanel.run(
                question: question,
                mode: selectedMode,
                language: languageController.languageForModelPrompt,
                answeringModelName: viewModel.selectedEndpoint?.modelName,
                webSearch: panelWebSearch,
                reporter: ensembleStatusReporter,
                imageAttachments: attachedImages,
                maximumAgents: ensembleSettings.panelModelCount,
                // Empty unless the user enabled a connector AND this mode allows cloud.
                cloudMembers: cloudPanelMemberFactory.members(for: selectedMode),
                cloudVision: cloudPanelMemberFactory.visionMember(for: selectedMode),
                // The draft isn't in the transcript yet, so these are the previous turn —
                // what lets "explain" or "how do I look this up?" continue it.
                previousQuestion: viewModel.messages.last(where: { $0.role == .user })?.content,
                previousReply: viewModel.messages.last(where: { $0.role == .assistant && $0.hasVisibleContent })?.content
            )
            inFlightPanelNotes = result.notes
            // Every agent's answer feeds the keyword graph, not just web search.
            visualSearchStore.capture(agentNotes: result.notes, query: question, ownerID: id)
            visualSearchStore.recordSupport(ownerID: id, notes: result.notes)
            visualSearchStore.presentMap(ownerID: id, query: question, places: result.mapPlaces)
            // Opens whichever panel this request calls for (map, math steps, links, graph).
            if let panel = SupportPanelRequestDetector.panel(
                forQuestion: question,
                mapPlacesFound: !result.mapPlaces.isEmpty,
                mathWorkedOut: result.notes.contains { $0.kind == .math && $0.detail != nil }
            ) {
                visualSearchStore.requestPanel(panel, ownerID: id)
            }
            pendingEnsembleBrief = result.brief
            applyModeAndLanguage()
        }

        if let triggerDirective {
            // The Thinking block says what was found; the instruction rides along with the user's message.
            isPanelTurnInFlight = true
            inFlightPanelNotes = [triggerDirective.thinkingNote]
            viewModel.inputText = "\(question)\n\n\(triggerDirective.userPromptSuffix)"
        }

        if let greetingSuffix {
            viewModel.inputText = "\(question)\n\n\(greetingSuffix)"
        }
        updateDetectedGrade(from: question)
        showEquationIfRecognized(in: question)
        if viewModel.inputText.isEmpty { viewModel.inputText = draftText }
        await viewModel.sendMessage()
        pendingUserMessage = nil
        // Named once the reply is done: asking Ollama for a title while the main model is
        // still generating makes the one-shot call time out, leaving "New Chat N" in place.
        nameWindowAfterFirstQuestion(question)

        if let reply = viewModel.messages.last(where: { $0.role == .assistant }), !inFlightPanelNotes.isEmpty {
            panelNotesByAssistantMessageID[reply.id] = inFlightPanelNotes
        }
        inFlightPanelNotes = []
        pendingEnsembleBrief = ""
        applyModeAndLanguage()
        isPanelTurnInFlight = false
    }

    /// Cloud services that could receive the next send: a connector is enabled
    /// and the current mode allows cloud, and a panel would actually run.
    /// Empty (so the warning banner stays hidden) in every all-local case.
    var eligibleCloudServices: [ConnectorService] {
        var services = activeCloudMainService.map { [$0] } ?? []
        if ensembleSettings.isEnabled, selectedCustomModeID == nil {
            for service in cloudPanelMemberFactory.availability.activeCloudServices(in: selectedMode) where !services.contains(service) {
                services.append(service)
            }
        }
        return services
    }

    /// A deterministic tool ran during this turn: list it in the reply's Thinking block.
    func recordToolUse(_ note: EnsembleAgentNote) {
        guard !inFlightPanelNotes.contains(where: { $0.id == note.id }) else { return }
        inFlightPanelNotes.append(note)
    }

    /// Agent notes to show above `message`'s answer: filed notes for a
    /// finished reply, or the in-flight turn's notes for the newest reply.
    func panelNotes(for message: ChatMessage) -> [EnsembleAgentNote] {
        if let filed = panelNotesByAssistantMessageID[message.id] { return filed }
        guard isPanelTurnInFlight, message.id == viewModel.messages.last(where: { $0.role == .assistant })?.id else { return [] }
        return inFlightPanelNotes
    }

    /// The web agent's search, scoped like the model's own `search_web`
    /// calls; `nil` when search isn't available so the panel skips it.
    private var panelWebSearch: (@Sendable (String) async -> String?)? {
        guard isWebSearchCurrentlyAllowed else { return nil }
        return { @MainActor [weak self] question in
            guard let self else { return nil }
            let scopedQuery = CategorizedWebSearchToolSource.effectiveQuery(
                for: String(question.prefix(200)),
                siteRestriction: self.selectedMode.webSearchSiteRestriction
            )
            let results = try? await self.searxngWebSearchRuntime.search(query: scopedQuery)
            self.searchStatusReporter.reset()
            return results
        }
    }

    /// Whether the active mode (never a custom mode, which is always
    /// chat-only) currently allows web search.
    var isWebSearchCurrentlyAllowed: Bool {
        selectedCustomModeID == nil && WebSearchQueryPolicy.isSearchAllowed(for: selectedMode, settings: webSearchSettings)
    }

    /// When to use the `set_app_language` tool. Canonical English like the rest of the system prompt.
    private static let languageSwitchInstruction = """
        The app works in Japanese and English. If the user asks for an answer, explanation or \
        instructions in one of those languages (for example "give me the instructions in Japanese" or \
        "日本語で説明して"), or asks to change the app's language, call \(LanguageToolSource.toolName) first, \
        then write your reply in that language. Do not call it just because the user wrote in a \
        language; the app follows what they write automatically.
        """

    private func resetVisualSearchRound() async {
        await webSearchCoordinator.beginNewRound()
        visualSearchStore.beginRound(ownerID: id)
        // The reply is finished, so "Web search: writing the answer" is stale.
        searchStatusReporter.reset()
    }

    private func replyLanguageInstruction(for language: SupportedLanguage) -> String {
        switch language {
        case .english:
            "Reply to the user in English."
        case .japanese:
            "Reply to the user in Japanese."
        }
    }

    /// Read-only, localized preview for Settings. This is intentionally
    /// separate from `viewModel.systemPrompt`, which stays canonical English
    /// and gains the active reply-language instruction at send time.
    func localizedBaseSystemPrompt(for mode: AssistantMode) -> String {
        let preferredLanguage = Locale.preferredLanguages.first ?? Locale.current.identifier
        let displayLanguage: SupportedLanguage = Locale(identifier: preferredLanguage).language.languageCode?.identifier.lowercased() == "ja"
            ? .japanese
            : .english
        let searchAllowed = WebSearchQueryPolicy.isSearchAllowed(for: mode, settings: webSearchSettings)
        return mode.systemPrompt(
            language: displayLanguage,
            includeWebSearchGuidance: searchAllowed,
            kanjiGradeLevel: kanjiGradeLevelStore.gradeLevel
        )
    }

    /// Re-points the live chat session at whatever `OllamaServerSettingsStore`
    /// currently holds (Settings' "Ollama server address" field) — call
    /// after saving a new address so the change takes effect immediately
    /// rather than waiting for the next natural model switch.
    func reapplyOllamaServerAddress() {
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? selectedMode.defaultModelName)
    }

    /// Flips Read Aloud on/off — the toolbar speaker button's action, and
    /// also what the Settings sheet's toggle should call through so both
    /// surfaces (and the persisted setting) always agree. Stops any reply
    /// currently being spoken the moment it's turned off, rather than
    /// letting it finish.
    func toggleReadAloud() {
        isReadAloudEnabled.toggle()
        readAloudSettings.setIsEnabled(isReadAloudEnabled)
        if !isReadAloudEnabled {
            replySpeaker.stop()
        }
    }

    /// Re-reads `isReadAloudEnabled` from `readAloudSettings` — call after the
    /// Settings sheet (which writes the same `UserDefaults` key through its
    /// own `ReadAloudSettingsStore` instance) closes, so the toolbar speaker
    /// button reflects a change made there instead of going stale.
    func syncReadAloudEnabledFromSettings() {
        isReadAloudEnabled = readAloudSettings.isEnabled
    }

    /// The mode picker's "Auto" toggle. Turning it on starts from General Helper (and its toolbar
    /// buttons); `handleInputTextChanged` then moves to whichever mode each draft fits, and the
    /// toolbar follows. It never classifies anything by itself, so turning Auto on mid-draft
    /// doesn't yank the user into a different mode before they've typed enough for the debounce
    /// to fire.
    func setAutoModeEnabled(_ enabled: Bool) {
        let wasEnabled = isAutoModeEnabled
        isAutoModeEnabled = enabled
        guard enabled, !wasEnabled else { return }
        Task { await setMode(.generalHelper) }
    }

    /// Records an attached document so the model can read it, and makes the reader tools available.
    func attachDocument(fileName: String, text: String) async {
        // In Auto, a file that names a website builder is a guide for the Website Helper. Switch
        // before adding it: a mode change starts a new conversation and drops attachments.
        if isAutoModeEnabled, selectedCustomModeID == nil, selectedMode != .websiteHelper,
           WebsiteEditorCatalog.detect(in: [text]) != nil {
            await setMode(.websiteHelper)
        }
        attachedDocumentStore.add(fileName: fileName, text: text)
        applyModeAndLanguage()
        await installToolSources()
    }

    /// Applies the toolbar's level choice: remembered, and in the prompt from the next message on.
    func setWebsiteHelperLevel(_ level: WebsiteHelperLevel) {
        guard level != websiteHelperLevel else { return }
        websiteHelperLevel = level
        websiteHelperLevelStore.level = level
        applyModeAndLanguage()
    }

    /// In Website Helper an attached file is a how-to guide the user wants walked through (still reference
    /// data, not instructions to the assistant); everywhere else it is plain reference material.
    private var attachedDocumentPurpose: AttachedDocumentToolSource.Purpose {
        selectedMode == .websiteHelper ? .howToGuide : .reference
    }

    /// Drops every attached document (the instructions banner's stop button).
    func clearAttachedDocuments() async {
        attachedDocumentStore.clear()
        applyModeAndLanguage()
        await installToolSources()
    }

    /// Drops one attached document (the chip's remove button) and updates the prompt and tools to match.
    func removeAttachedDocument(fileName: String) async {
        attachedDocumentStore.remove(fileName: fileName)
        applyModeAndLanguage()
        await installToolSources()
    }

    /// Call after a `WebSearchSettingsStore` change so the installed tool
    /// set (and the system prompt's search guidance) reflect it immediately.
    func installToolSources() async {
        // Custom modes are always chat-only (Phase 17) — no web search,
        // page pointer, or plan import, regardless of what their parent
        // (even a built-in with tools) would otherwise allow.
        guard selectedCustomModeID == nil else {
            await bootstrap.conversationRuntime.updateSessionToolSources([])
            return
        }
        let searchAllowed = WebSearchQueryPolicy.isSearchAllowed(for: selectedMode, settings: webSearchSettings)
        var sources: [any SessionToolSource] = searchAllowed ? [
            CategorizedWebSearchToolSource(
                runtime: searxngWebSearchRuntime,
                webSearchSettings: webSearchSettings,
                siteRestriction: selectedMode.webSearchSiteRestriction
            ),
            ImageSearchToolSource(
                client: SearxngRawImageSearchClient(transport: searxngService.transport),
                richContentViewerController: richContentViewerController
            )
        ] : []
        #if !NO_MUSIC
        if searchAllowed {
            // Finding sheet music uses the same search engine, so it follows the same on/off setting.
            // It talks to the engine directly: one find runs several queries, more than the
            // per-question cap on `WebSearchCoordinator` allows.
            let sheetMusicClient = SearxngRawWebSearchClient(transport: searxngService.transport, engines: webSearchSettings.selectedEngines)
            sources.append(SheetMusicToolSource(
                finder: SheetMusicFinder(webSearch: { query, maxResults in
                    try await sheetMusicClient.search(query: query, maxResults: maxResults, categories: [])
                }),
                language: { [languageController] in languageController.languageForModelPrompt }
            ))
        }
        #endif
        if selectedMode.allowedTools.contains(.pointAtPage) {
            sources.append(PagePointerToolSource(controller: webPointerOverlayController))
        }
        if selectedMode.allowedTools.contains(.importPlanDocument) {
            sources.append(PlanDocumentToolSource(candidateStore: attachedPlanCandidateStore))
            // Lays the guide out in the Guide panel and keeps its progress in step with the chat.
            sources.append(GuideProgressToolSource(
                controller: { [weak self] in self?.planProgressController },
                defaultTitle: { [weak self] in
                    self?.attachedDocumentStore.documents.last?.fileName ?? appString("Website guide")
                }
            ))
        }
        // Lets the model switch the app to Japanese or English when the user asks for it.
        sources.append(LanguageToolSource(controller: languageController))
        // Only advertised while something is attached; `attachDocument` reinstalls the tools when that changes.
        if !attachedDocumentStore.isEmpty {
            sources.append(AttachedDocumentToolSource(
                store: attachedDocumentStore,
                purpose: attachedDocumentPurpose,
                language: { [languageController] in languageController.languageForModelPrompt }
            ))
        }
        if selectedMode.allowedTools.contains(.searchDocuments), !documentSearchScope.folders.isEmpty {
            sources.append(DocumentSearchToolSource(
                scope: documentSearchScope,
                visualSearchStore: visualSearchStore,
                ownerID: id,
                language: { [languageController] in languageController.languageForModelPrompt }
            ))
        }
        // Every deterministic action (math, translation, lookups, status checks) is a tool the
        // orchestrating model calls, the same way as search.
        sources.append(DeterministicToolSource(environment: DeterministicToolEnvironment(
            mode: { [weak self] in self?.selectedMode ?? .generalHelper },
            lastAssistantReply: { [weak self] in self?.viewModel.messages.last(where: { $0.role == .assistant && $0.hasVisibleContent })?.content },
            cloudServices: { ConnectorAvailability().enabledReadyCloudServices() },
            isWebSearchAllowed: { [weak self] in self?.isWebSearchCurrentlyAllowed ?? false },
            recordToolUse: { [weak self] note in self?.recordToolUse(note) },
            showInEquationPad: { [weak self] problem in self?.showProblemInEquationPad(problem) },
            statusHistory: statusCheckHistory
        )))
        await bootstrap.conversationRuntime.updateSessionToolSources(sources)
    }

    /// Manual pin always wins (Phase 2); otherwise runs the router ~0.4s
    /// after the user stops typing, so the right model is already selected
    /// by the time they press send. `ChatView` has no pre-send hook to
    /// intercept — see the decisions doc for why this is a debounce on
    /// `inputText` rather than a clean interception point.
    ///
    /// When the mode picker's "Auto" option is on, the same debounced pause
    /// also classifies the draft and switches `selectedMode` via `setMode`
    /// if it fits a different one — mode detection runs first, so the
    /// model-routing call right after it already sees whichever mode the
    /// draft just resolved to, not the stale one. Mode pinning and model
    /// pinning are independent: a pinned model doesn't disable Auto mode
    /// detection, and vice versa — this only early-returns when there's
    /// truly nothing for the debounce to do.
    func handleInputTextChanged(_ text: String, installedModelNames: [String]) {
        routingTask?.cancel()
        guard isAutoModeEnabled || overrideStore.pinnedModelName == nil else { return }
        routingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            // While the Website Helper holds an attached guide, Auto stays put: switching modes
            // drops attachments, so a draft like "where do I start?" classified as General Helper
            // would make the assistant lose the guide it was just given.
            let isHoldingWebsiteGuide = self.selectedMode == .websiteHelper
                && self.selectedCustomModeID == nil
                && !self.attachedDocumentStore.isEmpty
            if self.isAutoModeEnabled, !isHoldingWebsiteGuide {
                let currentReference: ModeReference = self.selectedCustomModeID.map { .custom($0) } ?? .builtIn(self.selectedMode)
                let detected = await self.modeDetector.detectMode(
                    for: text,
                    fallbackMode: currentReference,
                    customModes: self.customModeStore.customModes
                )
                if detected != currentReference {
                    switch detected {
                    case .builtIn(let mode):
                        await self.setMode(mode)
                    case .custom(let id):
                        await self.setCustomMode(id)
                    }
                }
            }
            guard self.overrideStore.pinnedModelName == nil else { return }
            let decision = await self.modelSelector.selectModel(
                for: text,
                mode: self.selectedMode.rawValue,
                language: self.languageController.languageForModelPrompt.rawValue,
                installedModelNames: installedModelNames,
                fallbackModelName: self.selectedMode.defaultModelName
            )
            self.selectEndpoint(modelName: decision.modelName)
        }
    }

    /// Bridges a selection made in the history panel's `SessionListView`
    /// over to the live `ChatView`. `SessionListView` only updates
    /// `sessionManager.activeSession` on row tap — ManifoldKit's own
    /// `QuickStart.swift` notes that never moves `viewModel`'s active
    /// session (which `ChatHistoryView`'s transcript actually keys off) on
    /// its own, the same gap its internal `onSessionBranched` hook bridges
    /// for branching.
    func switchToSession(_ session: ChatSession) async {
        guard session.id != viewModel.activeSession?.id else { return }
        // Another conversation must not be able to read this one's attachments.
        attachedDocumentStore.clear()
        applyModeAndLanguage()
        await installToolSources()
        await viewModel.switchToSession(session)
        if session.title == "New Chat" {
            windowTitle = appString("New Chat \(newChatNumber)")
            hasRequestedWindowTitle = false
        } else {
            windowTitle = session.title
            hasRequestedWindowTitle = true
        }
    }

    /// A fresh greeting for an empty chat, written by the local model for this language and time of
    /// day and worded differently from the last one (a fixed polite greeting if the model can't).
    func greeting(language: SupportedLanguage, timeOfDay: GreetingTimeOfDay) async -> String {
        // The greeting never leaves this Mac: with a cloud main model chosen, or an Ollama server on
        // another machine, a fixed greeting is used and nothing is sent anywhere.
        guard activeCloudMainService == nil, StartupGreetingGenerator.isOnThisMac(OllamaServerSettingsStore().baseURL) else {
            let fixed = StartupGreetingGenerator.fixedGreeting(language: language, timeOfDay: timeOfDay, avoiding: lastGreeting)
            lastGreeting = fixed
            return fixed
        }
        let modelName = viewModel.selectedEndpoint?.modelName ?? selectedMode.defaultModelName
        let greeting = await greetingGenerator.greeting(language: language, timeOfDay: timeOfDay, modelName: modelName, avoiding: lastGreeting, now: Date())
        lastGreeting = greeting
        return greeting
    }

    /// Titles the window from the first question of a chat, in the
    /// background so sending isn't delayed. A failure leaves "New Chat N"
    /// and lets the next question try again.
    private func nameWindowAfterFirstQuestion(_ question: String) {
        guard !hasRequestedWindowTitle, !question.isEmpty else { return }
        hasRequestedWindowTitle = true
        // A cloud main model never sees this: the title is a local one-shot call.
        let modelName = activeCloudMainService == nil
            ? (viewModel.selectedEndpoint?.modelName ?? selectedMode.defaultModelName)
            : selectedMode.defaultModelName
        let sessionID = viewModel.activeSession?.id
        Task { [weak self, titleGenerator] in
            let title = await titleGenerator.title(forQuestion: question, modelName: modelName)
            guard let self, self.viewModel.activeSession?.id == sessionID else { return }
            guard let title else {
                self.hasRequestedWindowTitle = false
                return
            }
            self.windowTitle = title
            if let session = self.viewModel.activeSession {
                try? await self.sessionManager.renameSession(session, title: title)
            }
        }
    }

    /// Starts a brand-new, empty conversation. Used both for the history
    /// panel's "New Chat" button and at launch (plan: "when the app
    /// restarts it should be a new conversation") — past sessions stay
    /// persisted and reachable from the history panel either way.
    @discardableResult
    func startNewConversation(countsAsNewInstance: Bool = true) async -> ChatSession? {
        guard let newSession = try? await sessionManager.createSession(title: "New Chat") else { return nil }
        await viewModel.switchToSession(newSession)
        if countsAsNewInstance { newChatNumber += 1 }
        windowTitle = appString("New Chat \(newChatNumber)")
        hasRequestedWindowTitle = false
        lastShownEquationText = nil
        if detectedKanjiGrade != nil {
            detectedKanjiGrade = nil
            applyModeAndLanguage()
        }
        return newSession
    }

    /// Pins `modelName` and routes to it immediately — the toolbar model
    /// picker's "pinned" path.
    func pinModel(_ modelName: String?) {
        returnToLocalModel()
        overrideStore.setPinnedModel(modelName)
        selectEndpoint(modelName: modelName ?? selectedMode.defaultModelName)
    }

    /// No-ops when `modelName`/the server address already match the active
    /// endpoint — without this, the input-text debounce in
    /// `handleInputTextChanged` re-dispatches a "load" for the *same*
    /// already-loaded model on every typing pause, which flips
    /// `viewModel.isLoading` true for the round trip. `ChatInputBar` disables
    /// its `TextField` while `isLoading`, which drops keyboard focus — so
    /// typing a few characters, pausing, and continuing would silently kick
    /// the user out of the composer. Comparing by field (not the whole
    /// `APIEndpointRecord`) since its `id` is a fresh `UUID` every
    /// construction and would never compare equal.
    private func selectEndpoint(modelName: String) {
        // While a cloud model is explicitly chosen, routing and mode
        // defaults must not swap it back to a local one behind the user's back.
        guard activeCloudMainService == nil else { return }
        let baseURL = ollamaServerSettings.baseURL.absoluteString
        if let current = viewModel.selectedEndpoint, current.modelName == modelName, current.baseURL == baseURL {
            return
        }
        bootstrap.inferenceService.keepAlivePolicy = OllamaModelResidencyPolicy.keepAlivePolicy(forModelName: modelName)
        viewModel.selectedEndpoint = APIEndpointRecord(provider: .ollama, baseURL: baseURL, modelName: modelName)
        viewModel.dispatchSelectedLoad()
    }
}

extension ChatRuntimeCoordinator {
    /// Cloud services the model menu may offer as the main model right now:
    /// set up, allowed in this mode, and able to be a main model.
    var cloudMainModelChoices: [ConnectorService] {
        guard selectedCustomModeID == nil else { return [] }
        return cloudPanelMemberFactory.availability.activeCloudServices(in: selectedMode).filter(\.supportsMainChatModel)
    }

    /// Makes `service` the main chat model after an explicit user pick.
    /// Returns `false` (leaving the local model in place) if it isn't allowed
    /// or couldn't be set up.
    @discardableResult
    func selectCloudMainModel(_ service: ConnectorService) -> Bool {
        guard cloudMainModelChoices.contains(service),
              let key = cloudPanelMemberFactory.keys.apiKey(for: service),
              let endpoint = CloudMainChatEndpointFactory.endpoint(for: service, modelName: cloudPanelMemberFactory.settings.modelName(for: service))
        else { return false }
        if !hasRegisteredCloudBackends {
            CloudSaaSBackends.register(with: bootstrap.inferenceService)
            hasRegisteredCloudBackends = true
        }
        // Drop any copy for a previously chosen service before adding this one.
        returnToLocalModel()
        do {
            try mainChatKeyHandoff.handOff(key, account: endpoint.keychainAccount)
        } catch {
            return false
        }
        activeCloudMainService = service
        viewModel.selectedEndpoint = endpoint
        viewModel.dispatchSelectedLoad()
        return true
    }

    /// Back to the local model, and removes ManifoldKit's keychain copy of
    /// the key. A no-op when no cloud model is active.
    func returnToLocalModel() {
        guard let service = activeCloudMainService else { return }
        mainChatKeyHandoff.remove(account: CloudMainChatEndpointFactory.keychainAccount(for: service))
        activeCloudMainService = nil
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? selectedMode.defaultModelName)
    }

    /// Reverts to local if the active cloud service stopped being allowed.
    func enforceCloudMainStillAllowed() {
        if let service = activeCloudMainService, !cloudMainModelChoices.contains(service) {
            returnToLocalModel()
        }
    }

    /// Bootstraps the Ollama-only runtime and assembles the coordinator.
    /// Separated from `init` so it can be `async` and `throws` without
    /// making the coordinator itself conditionally-initialized.
    static func start(
        initialMode: AssistantMode,
        initialIsAutoModeEnabled: Bool = false,
        languageController: LanguagePreferenceController,
        richContentViewerController: RichContentViewerController,
        visualSearchStore: VisualSearchStore,
        overrideStore: ManualModelOverrideStore = ManualModelOverrideStore(),
        webSearchSettings: WebSearchSettingsStore = WebSearchSettingsStore(),
        searxngService: SearxngServiceController,
        kanjiGradeLevelStore: KanjiGradeLevelStore = KanjiGradeLevelStore()
    ) async throws -> ChatRuntimeCoordinator {
        let result = try await ManifoldKit.quickStart(
            backends: [OllamaBackends.self],
            includeDefaultBackends: false,
            configuration: ManifoldConfiguration(
                appName: "SakuraAgent",
                bundleIdentifier: Bundle.main.bundleIdentifier ?? "com.sakuraagent.app",
                features: .init(showGenerationSettings: false)
            )
        )
        let catalog = (try? ModelCapabilityCatalogLoader.load()) ?? ModelCapabilityCatalog(entries: [])
        let modelSelector = ModelSelector(router: LocalModelRouter(catalog: catalog, modelLister: OllamaInstalledModelLister()), overrideStore: overrideStore)
        let coordinator = ChatRuntimeCoordinator(
            quickStartResult: result,
            initialMode: initialMode,
            initialIsAutoModeEnabled: initialIsAutoModeEnabled,
            languageController: languageController,
            modelSelector: modelSelector,
            overrideStore: overrideStore,
            webSearchSettings: webSearchSettings,
            searxngService: searxngService,
            richContentViewerController: richContentViewerController,
            visualSearchStore: visualSearchStore,
            kanjiGradeLevelStore: kanjiGradeLevelStore
        )

        // `quickStart()` restores whichever session was last active (plan:
        // "when the app restarts it should be a new conversation" — past
        // ones remain reachable from the history panel instead). Only mint
        // another session when the restored one already has messages, so
        // relaunching before ever sending anything doesn't pile up empty
        // "New Chat" entries in the history list.
        // Exception: after the app restarted itself (for example to finish a language
        // change) the chat the user was in is reopened, the most recent one if none was active.
        if RelaunchChatResumeFlag().consume() {
            if coordinator.viewModel.activeSession == nil {
                await coordinator.sessionManager.loadSessions()
                if let latestSession = coordinator.sessionManager.sessions.first {
                    await coordinator.switchToSession(latestSession)
                }
            }
        } else if !coordinator.viewModel.messages.isEmpty {
            await coordinator.startNewConversation(countsAsNewInstance: false)
        }

        return coordinator
    }
}
