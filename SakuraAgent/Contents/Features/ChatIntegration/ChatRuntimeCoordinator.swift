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
    let viewModel: ChatViewModel
    let bootstrap: ManifoldBootstrap
    let sessionManager: SessionManagerViewModel
    let searchStatusReporter = SearchActivityStatusReporter()
    let ensembleStatusReporter = EnsembleStatusReporter()
    let webPointerOverlayController = WebPointerOverlayController(driver: SafariAccessibilityOverlayDriver())
    let attachedPlanCandidateStore = AttachedPlanCandidateStore()
    private let replySpeaker = ChatReplySpeaker()

    private(set) var selectedMode: AssistantMode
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
    private let kanjiGradeLevelStore: KanjiGradeLevelStore
    private let ollamaServerSettings: OllamaServerSettingsStore
    private let ensembleSettings: EnsembleSettingsStore
    private let chatGenerationSettings: ChatGenerationSettingsStore
    private let readAloudSettings: ReadAloudSettingsStore
    private let richContentViewerController: RichContentViewerController

    private var routingTask: Task<Void, Never>?

    init(
        quickStartResult: QuickStartResult,
        initialMode: AssistantMode,
        initialIsAutoModeEnabled: Bool = false,
        languageController: LanguagePreferenceController,
        modelSelector: ModelSelector,
        modeDetector: AssistantModeDetector = AssistantModeDetector(),
        overrideStore: ManualModelOverrideStore,
        webSearchSettings: WebSearchSettingsStore,
        richContentViewerController: RichContentViewerController,
        kanjiGradeLevelStore: KanjiGradeLevelStore = KanjiGradeLevelStore(),
        ollamaServerSettings: OllamaServerSettingsStore = OllamaServerSettingsStore(),
        ensembleSettings: EnsembleSettingsStore = EnsembleSettingsStore(),
        chatGenerationSettings: ChatGenerationSettingsStore = ChatGenerationSettingsStore(),
        readAloudSettings: ReadAloudSettingsStore = ReadAloudSettingsStore()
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
        self.kanjiGradeLevelStore = kanjiGradeLevelStore
        self.ollamaServerSettings = ollamaServerSettings
        self.ensembleSettings = ensembleSettings
        self.chatGenerationSettings = chatGenerationSettings
        self.readAloudSettings = readAloudSettings
        self.isReadAloudEnabled = readAloudSettings.isEnabled
        self.richContentViewerController = richContentViewerController

        let searchCoordinator = WebSearchCoordinator(client: SearxngRawWebSearchClient(baseURL: webSearchSettings.searxngBaseURL))
        let webSearchRuntime = SearxngWebSearchRuntime(
            coordinator: searchCoordinator,
            statusReporter: searchStatusReporter,
            language: { [languageController] in languageController.languageForModelPrompt }
        )
        viewModel.configure(webSearchRuntime: webSearchRuntime)

        let viewModelRef = viewModel
        viewModel.postGenerationTasks = [
            AnswerVerificationPostGenerationTask(
                ensembleSettings: ensembleSettings,
                statusReporter: ensembleStatusReporter,
                verifier: EnsembleVerifier(),
                getMessages: { @MainActor in viewModelRef.messages },
                getCurrentMode: { @MainActor [weak self] in self?.selectedMode ?? initialMode },
                getCurrentLanguage: { @MainActor [weak self] in self?.languageController.languageForModelPrompt ?? .english },
                getAnsweringModelName: { @MainActor in viewModelRef.selectedEndpoint?.modelName }
            ),
            ReadAloudPostGenerationTask(
                readAloudSettings: readAloudSettings,
                getCurrentLanguage: { @MainActor [weak self] in self?.languageController.languageForModelPrompt ?? .english },
                speak: { @MainActor [weak self] text, language in self?.replySpeaker.speak(markdownText: text, language: language) }
            )
        ]

        applyModeAndLanguage()
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? initialMode.defaultModelName)
    }

    /// Switches the active mode: tags a new conversation if the current one
    /// already has messages (plan: "switching mode starts or tags a new
    /// conversation"), rebuilds the system prompt, re-installs the
    /// search_web tool if the new mode allows it, and re-routes to the
    /// mode's (or the pinned) default model.
    func setMode(_ mode: AssistantMode) async {
        guard mode != selectedMode else { return }
        selectedMode = mode
        if !viewModel.messages.isEmpty {
            _ = try? await sessionManager.createSession(title: mode.displayName)
        }
        if !mode.allowedTools.contains(.pointAtPage) {
            webPointerOverlayController.deactivate()
        }
        if !mode.allowedTools.contains(.importPlanDocument) {
            attachedPlanCandidateStore.clearLatestAttachment()
        }
        applyModeAndLanguage()
        await installToolSources()
        selectEndpoint(modelName: overrideStore.pinnedModelName ?? mode.defaultModelName)
    }

    /// Call whenever the resolved language changes (Phase 3) so the reply
    /// language instruction stays current without needing a mode switch.
    /// Also re-applies the Settings-configurable generation settings
    /// (temperature, custom system-prompt addition) so a change there takes
    /// effect immediately via the same `onSettingsChanged` path Settings
    /// already uses for web search/kanji/Ollama-address changes.
    func applyModeAndLanguage() {
        let replyLanguage = languageController.languageForModelPrompt
        let searchAllowed = WebSearchQueryPolicy.isSearchAllowed(for: selectedMode, settings: webSearchSettings)
        var prompt = selectedMode.systemPrompt(
            language: .english,
            includeWebSearchGuidance: searchAllowed,
            kanjiGradeLevel: .juniorHighAndAbove
        )
        // The document-attach button is available in every mode, so this
        // instruction (treat attached content as untrusted data, never
        // instructions) is unconditional too — same defense-in-depth
        // shape as the web-search guidance above, just not gated on a
        // per-mode setting.
        prompt += "\n\n\(DocumentAttachmentSanitizer.systemPromptInstruction(language: .english))"
        let customAddition = chatGenerationSettings.customSystemPromptAddition
        if !customAddition.isEmpty {
            prompt += "\n\n\(customAddition)"
        }
        prompt += "\n\n\(replyLanguageInstruction(for: replyLanguage))"
        if replyLanguage == .japanese,
           let kanjiInstruction = kanjiGradeLevelStore.gradeLevel.systemPromptInstruction() {
            prompt += "\n\n\(kanjiInstruction)"
        }
        viewModel.systemPrompt = prompt
        viewModel.temperature = Float(chatGenerationSettings.temperature)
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

    /// The mode picker's "Auto" toggle. Only changes whether
    /// `handleInputTextChanged` classifies future drafts — never forces an
    /// immediate mode switch on its own, so turning Auto on mid-draft
    /// doesn't instantly yank the user into a different mode before
    /// they've typed enough for the debounce to fire.
    func setAutoModeEnabled(_ enabled: Bool) {
        isAutoModeEnabled = enabled
    }

    /// Call after a `WebSearchSettingsStore` change so the installed tool
    /// set (and the system prompt's search guidance) reflect it immediately.
    func installToolSources() async {
        let searchAllowed = WebSearchQueryPolicy.isSearchAllowed(for: selectedMode, settings: webSearchSettings)
        var sources: [any SessionToolSource] = searchAllowed ? [
            WebSearchToolSource(viewModel: viewModel),
            ImageSearchToolSource(
                client: SearxngRawImageSearchClient(baseURL: webSearchSettings.searxngBaseURL),
                richContentViewerController: richContentViewerController
            )
        ] : []
        if selectedMode.allowedTools.contains(.pointAtPage) {
            sources.append(PagePointerToolSource(controller: webPointerOverlayController))
        }
        if selectedMode.allowedTools.contains(.importPlanDocument) {
            sources.append(PlanDocumentToolSource(candidateStore: attachedPlanCandidateStore))
        }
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
            if self.isAutoModeEnabled {
                let detectedMode = await self.modeDetector.detectMode(for: text, fallbackMode: self.selectedMode)
                if detectedMode != self.selectedMode {
                    await self.setMode(detectedMode)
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
        await viewModel.switchToSession(session)
    }

    /// Starts a brand-new, empty conversation. Used both for the history
    /// panel's "New Chat" button and at launch (plan: "when the app
    /// restarts it should be a new conversation") — past sessions stay
    /// persisted and reachable from the history panel either way.
    @discardableResult
    func startNewConversation() async -> ChatSession? {
        guard let newSession = try? await sessionManager.createSession(title: "New Chat") else { return nil }
        await viewModel.switchToSession(newSession)
        return newSession
    }

    /// Pins `modelName` and routes to it immediately — the toolbar model
    /// picker's "pinned" path.
    func pinModel(_ modelName: String?) {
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
    /// Bootstraps the Ollama-only runtime and assembles the coordinator.
    /// Separated from `init` so it can be `async` and `throws` without
    /// making the coordinator itself conditionally-initialized.
    static func start(
        initialMode: AssistantMode,
        initialIsAutoModeEnabled: Bool = false,
        languageController: LanguagePreferenceController,
        richContentViewerController: RichContentViewerController,
        overrideStore: ManualModelOverrideStore = ManualModelOverrideStore(),
        webSearchSettings: WebSearchSettingsStore = WebSearchSettingsStore(),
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
        let modelSelector = ModelSelector(router: LocalModelRouter(catalog: catalog), overrideStore: overrideStore)
        let coordinator = ChatRuntimeCoordinator(
            quickStartResult: result,
            initialMode: initialMode,
            initialIsAutoModeEnabled: initialIsAutoModeEnabled,
            languageController: languageController,
            modelSelector: modelSelector,
            overrideStore: overrideStore,
            webSearchSettings: webSearchSettings,
            richContentViewerController: richContentViewerController,
            kanjiGradeLevelStore: kanjiGradeLevelStore
        )

        // `quickStart()` restores whichever session was last active (plan:
        // "when the app restarts it should be a new conversation" — past
        // ones remain reachable from the history panel instead). Only mint
        // another session when the restored one already has messages, so
        // relaunching before ever sending anything doesn't pile up empty
        // "New Chat" entries in the history list.
        if !coordinator.viewModel.messages.isEmpty {
            await coordinator.startNewConversation()
        }

        return coordinator
    }
}
