import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import ManifoldKit
import AppKit

/// The main cohesive app window (plan: "one cohesive app window"). Hosts
/// ManifoldKit's `ChatView` and wires the toolbar to everything built in
/// Phases 2–7: mode dropdown, language selector, model picker, plan
/// upload, and the floating checklist's show/hide toggle (Website Helper
/// only, per the plan).
struct MainChatWindowView: View {
    let coordinator: ChatRuntimeCoordinator
    let languageController: LanguagePreferenceController
    let planProgressController: WebsitePlanProgressController
    let floatingChecklistController: FloatingChecklistPanelController
    let connectionMonitor: OllamaConnectionMonitor
    let updateCheckCoordinator: UpdateCheckCoordinator
    let webSearchSettings: WebSearchSettingsStore
    let kanjiGradeLevelStore: KanjiGradeLevelStore
    /// Owned by `SakuraAgentApp`, not here — the dictation window (a
    /// sibling `Window` scene) needs to observe the same live recognition
    /// session this view's mic button starts, and scenes can only share
    /// state that's injected from above both of them.
    let voiceInputCoordinator: VoiceInputCoordinator
    let richContentViewerController: RichContentViewerController
    /// Owned by `SakuraAgentApp`, same arm's-length relationship as
    /// `voiceInputCoordinator` above — the equation pad is a sibling
    /// `Window` scene, not a child view, so it can't reach
    /// `coordinator.viewModel` directly and instead calls back through
    /// `onInsertText` (wired up in `.task` below).
    let equationInputCoordinator: EquationInputCoordinator
    /// Owned by `SakuraAgentApp`/`ContentView`, same arm's-length
    /// relationship as `voiceInputCoordinator` — read by the Settings
    /// sheet and by the chat-input advisory check, neither of which
    /// needs to own the system permission request itself.
    let declaredAgeRangeProvider: DeclaredAgeRangeProvider
    /// Owned by `SakuraAgentApp`, same arm's-length relationship as
    /// `richContentViewerController` — the separate "Search Results"
    /// window is a sibling `Window` scene, not a child view.
    let visualSearchStore: VisualSearchStore
    /// Owned by `SakuraAgentApp`, same arm's-length relationship as
    /// `equationInputCoordinator` — the Scan Homework window is a sibling
    /// `Window` scene and hands equations back through `onInsertText`.
    let homeworkScanCoordinator: HomeworkScanCoordinator
    /// Owned by `ContentView`, threaded through just so Settings' "Startup
    /// Status" section can show the same checklist the splash screen does.
    let startupCoordinator: StartupCoordinator
    /// Owned by `AppDelegate`/`ContentView`, same reasoning as
    /// `startupCoordinator` — Settings' "Startup Status" section also shows
    /// and can restart the private search engine.
    let searxngService: SearxngServiceController

    @State private var showModelManagement = false
    /// The one panel showing as the slide-out; `nil` = none open by default.
    @State private var slideOutPanel: SupportPanel?
    @State private var selectedMode: AssistantMode = .generalHelper
    @State private var documentAttachmentAlertMessage: String?
    @State private var isShowingSettings = false
    /// Re-read from `kanjiGradeLevelStore` whenever Settings closes, so the
    /// Homework Helper corner badge follows the grade picker.
    @State private var shownGradeSetting: GradeLevelSetting?
    @State private var installedModelNames: [String] = []
    @State private var hoverViewModel = ChecklistItemHoverGuidanceViewModel()
    @State private var voiceInputAlertMessage: String?
    @State private var detectedCheckMyAnswerSplit: HomeworkAnswerSplit?
    @State private var isShowingCheckMyAnswerPopup = false
    @State private var detectedMathNotation: String?
    @State private var returnKeySendMonitor: Any?
    @State private var isShowingChatHistory = false
    @State private var detectedChatTrigger: ChatTriggerMatch?
    @State private var isRunningChatTrigger = false
    @State private var chatTriggerFailed = false
    @State private var triggerPopupContext: TriggerPopupContext?
    @State private var statusCheckSteps: [StatusCheckStep]?
    @State private var promptSafetyWarning: String?
    @State private var promptSafetyCheckTask: Task<Void, Never>?

    private let promptSafetyChecker = PromptSafetyChecker()

    private let chatTriggerSettings = ChatTriggerSettingsStore()
    private let lastSelectedModeStore = LastSelectedModeStore()
    private let chatTriggerActionRunner = ChatTriggerActionRunner()
    private let customModeStore = CustomModeStore()

    private struct TriggerPopupContext: Identifiable {
        let id = UUID()
        let action: ChatTriggerAction
        let kind: ChatTriggerKind
        let sourceText: String
    }

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(spacing: 0) {
            OllamaConnectionBannerView(monitor: connectionMonitor)
            checkMyAnswerBanner
            mathNotationBanner
            chatTriggerBanner
            promptSafetyBanner
            chatArea
            LookupActivityStatusView(
                searchStatusReporter: coordinator.searchStatusReporter,
                ensembleStatusReporter: coordinator.ensembleStatusReporter,
                isDictionaryLookupRunning: isRunningChatTrigger
            )
            autoModeResolvedModeRow
        }
        .environment(coordinator.viewModel)
        .modelContainer(coordinator.bootstrap.modelContainer)
        .modifier(VisualSearchChatModifier(
            store: visualSearchStore,
            coordinator: coordinator,
            languageController: languageController,
            slideOutPanel: $slideOutPanel,
            planProgressController: planProgressController,
            onStartGuideStep: { startGuideStep($0) },
            onFinishGuideStep: { finishGuideStep($0) }
        ))
        .navigationTitle(coordinator.windowTitle)
        .toolbar {
            ToolbarItemGroup {
                SupportPanelToolbar(
                    store: visualSearchStore,
                    ownsResults: visualSearchStore.ownerID == coordinator.id || visualSearchStore.ownerID == nil,
                    slideOutPanel: $slideOutPanel,
                    showsGuide: toolbarButtons.websiteHelper,
                    showsFolders: toolbarButtons.documentFolders
                )
                AssistantModeSelector(
                    selectedMode: $selectedMode,
                    isAutoModeEnabled: isAutoModeEnabledBinding,
                    customModes: customModeStore.customModes,
                    selectedCustomModeID: coordinator.selectedCustomModeID,
                    onSelectCustomMode: { id in
                        Task { await coordinator.setCustomMode(id) }
                    }
                )
                if toolbarButtons.websiteHelper {
                    websiteHelperLevelMenu
                }
                LanguageSelectorView(controller: languageController)
                modelPickerMenu
                // The same picker and the same rules as the composer's paperclip.
                Button {
                    presentAttachmentPicker()
                } label: {
                    Label(appString("Attach a file"), systemImage: "doc.badge.plus")
                }
                .disabled(coordinator.viewModel.isGenerating || coordinator.isPanelTurnInFlight)
                .help(appString("Attach an image or a document (text, Markdown, Pages, Word, PDF, code, math) to this message"))
                .accessibilityLabel(appString("Attach a file"))
                if toolbarButtons.websiteHelper {
                    Button {
                        presentPlanPicker()
                    } label: {
                        Label(appString("Upload Plan"), systemImage: "list.bullet.clipboard")
                    }
                    .help(appString("Use a checklist file as your instructions for this site"))
                    .accessibilityLabel(appString("Upload Plan"))
                    Button {
                        floatingChecklistController.toggleVisibility()
                    } label: {
                        Label(appString("Checklist"), systemImage: "checklist")
                    }
                    .help(appString("Show or hide the floating step-by-step checklist"))
                    .accessibilityLabel(appString("Toggle floating checklist"))
                }
                if toolbarButtons.pagePointer {
                    pagePointerButton
                }
                chatHistoryButton
                voiceInputButton
                readAloudButton
                if toolbarButtons.homework {
                    homeworkScanButton
                    equationInputButton
                }
                dictionaryLookupButton
                #if !NO_MUSIC
                musicButton
                #endif
                userPreferenceMemoryButton
                Button {
                    isShowingSettings = true
                } label: {
                    Label(appString("Settings"), systemImage: "gear")
                }
                .help(appString("Open settings"))
                .accessibilityLabel(appString("Settings"))
            }
        }
        .task {
            // The guide tools and the prompt read the shared plan through the coordinator.
            coordinator.planProgressController = planProgressController
            coordinator.applyModeAndLanguage()
            await refreshInstalledModelNames()
            connectionMonitor.startMonitoring()
            GlobalChecklistShortcut.register {
                floatingChecklistController.toggleVisibility()
            }
            installReturnKeySendMonitor()
            equationInputCoordinator.onInsertText = { text in
                appendToInputText(text)
            }
            coordinator.showInEquationPad = { problem in
                equationInputCoordinator.show(problem)
            }
            equationInputCoordinator.tools.answerToolsEnabled = !isHomeworkHelperActive
            homeworkScanCoordinator.language = languageController.languageForModelPrompt
            homeworkScanCoordinator.onInsertText = { text in
                // Scanned problems are teaching material: make sure Homework
                // Helper is the active mode before they land in the input.
                selectedMode = .homeworkHelper
                appendToInputText(text)
            }
        }
        .onDisappear {
            connectionMonitor.stopMonitoring()
            removeReturnKeySendMonitor()
        }
        .onReceive(NotificationCenter.default.publisher(for: .sakuraAgentShowSettings)) { _ in
            isShowingSettings = true
        }
        .onChange(of: selectedMode) { _, newMode in
            Task {
                await coordinator.setMode(newMode)
                updateFloatingChecklistVisibility()
            }
            // Skip while Auto is on: the mode just detected shouldn't
            // silently overwrite the persisted "Auto" choice with
            // whatever it happened to resolve to this time.
            if !coordinator.isAutoModeEnabled {
                lastSelectedModeStore.setLastSelection(.specific(newMode))
            }
        }
        .onChange(of: coordinator.selectedMode, initial: true) { _, newMode in
            // `initial: true` also syncs this view's own `@State` to
            // whatever mode `coordinator` actually started with (restored
            // from `LastSelectedModeStore`, independent of this property's
            // own hardcoded literal default) the moment this view appears.
            // After that, mirrors `coordinator.selectedMode` back here
            // whenever Auto-detection changes it out from under the
            // picker (`handleInputTextChanged` calls `coordinator.setMode`
            // directly, bypassing this view's binding) — otherwise the
            // picker's display and every `selectedMode`-gated view below
            // would go stale. `coordinator.setMode` itself no-ops on an
            // unchanged mode, so the `.onChange(of: selectedMode)` this
            // triggers in turn can't loop.
            guard selectedMode != newMode else { return }
            selectedMode = newMode
        }
        .onChange(of: languageController.preference) { _, _ in
            coordinator.applyModeAndLanguage()
        }
        .onChange(of: richContentViewerController.currentItem) { _, newItem in
            guard newItem != nil else { return }
            openWindow(id: "search-media")
        }
        .onChange(of: voiceInputCoordinator.state) { _, newState in
            // Catches recognition ending on its own (a final result auto-
            // stops the session) — `toggleVoiceInput()`'s own dismiss only
            // covers the user tapping the mic button again.
            if newState != .listening {
                dismissWindow(id: "dictation")
            }
        }
        .modifier(EquationPadOpeningModifier(equationInputCoordinator: equationInputCoordinator, isHomeworkHelperActive: isHomeworkHelperActive))
        .onChange(of: equationInputCoordinator.isPadOpen) { _, isOpen in
            // Covers both Insert (the coordinator closes itself) and the
            // user closing the pad window directly — same "ended on its
            // own" pattern as the dictation window above.
            if !isOpen {
                dismissWindow(id: "equation-pad")
            }
        }
        .onChange(of: coordinator.viewModel.inputText) { _, newText in
            coordinator.handleInputTextChanged(newText, installedModelNames: installedModelNames)
            updateDetectedCheckMyAnswerSplit(for: newText)
            updateDetectedMathNotation(for: newText)
            updateDetectedChatTrigger(for: newText)
            updateDetectedPromptSafety(for: newText)
            // Covers both typed and dictated input — `VoiceInputCoordinator`
            // writes transcription results into this same `inputText`
            // property (see `toggleVoiceInput()` below), so one hook
            // handles automatic Japanese detection for both input paths.
            languageController.handleUserInput(newText)
        }
        .modifier(MathStepRevealModifier(coordinator: coordinator, store: visualSearchStore))
        .onChange(of: planProgressController.activePlan?.id) { _, _ in
            updateFloatingChecklistVisibility()
        }
        .modifier(GuidePanelSyncModifier(
            planProgressController: planProgressController,
            coordinator: coordinator,
            toolbarButtons: toolbarButtons,
            slideOutPanel: $slideOutPanel
        ))
        .onChange(of: coordinator.attachedPlanCandidateStore.importedPlanEvent?.id) { _, newValue in
            // `PlanDocumentToolSource` only publishes an event here after
            // the model itself decided an attached document reads as a
            // plan and `MarkdownPlanImporter` parsed it successfully —
            // this view's job is just applying that to the shared plan
            // state, same as the manual "Upload Plan" button already does.
            guard newValue != nil, let plan = coordinator.attachedPlanCandidateStore.consumeImportedPlanEvent() else { return }
            planProgressController.setActivePlan(plan)
            updateFloatingChecklistVisibility()
        }
        .onChange(of: coordinator.sessionManager.activeSession) { _, newSession in
            // `SessionListView` (in the history sheet) only updates
            // `sessionManager.activeSession` on row tap — it never moves the
            // live `ChatView`, which keys off `viewModel.activeSessionID`
            // instead. Bridge the two here, same as ManifoldKit's own
            // `onSessionBranched` hook does internally for branching.
            guard let newSession else { return }
            Task {
                await coordinator.switchToSession(newSession)
                isShowingChatHistory = false
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SakuraAgentSettingsView(
                webSearchSettings: webSearchSettings,
                updateCheckCoordinator: updateCheckCoordinator,
                kanjiGradeLevelStore: kanjiGradeLevelStore,
                systemPromptPreview: coordinator.localizedBaseSystemPrompt(for: selectedMode),
                declaredAgeRangeProvider: declaredAgeRangeProvider,
                startupCoordinator: startupCoordinator,
                searxngService: searxngService,
                connectionMonitor: connectionMonitor,
                languageController: languageController
            ) {
                Task {
                    coordinator.applyModeAndLanguage()
                    await coordinator.installToolSources()
                    coordinator.reapplyOllamaServerAddress()
                    coordinator.syncReadAloudEnabledFromSettings()
                    shownGradeSetting = kanjiGradeLevelStore.setting
                }
            }
        }
        .sheet(isPresented: $isShowingChatHistory) {
            ChatHistoryPanelView(coordinator: coordinator, isPresented: $isShowingChatHistory)
        }
        .sheet(isPresented: $isShowingCheckMyAnswerPopup) {
            if let split = detectedCheckMyAnswerSplit {
                HomeworkAnswerCheckPopupView(split: split, language: languageController.languageForModelPrompt) {
                    isShowingCheckMyAnswerPopup = false
                }
            }
        }
        .statusCheckResultSheet(steps: $statusCheckSteps)
        .sheet(item: $triggerPopupContext) { context in
            TranslatedResponsePopupView(action: context.action, kind: context.kind, sourceText: context.sourceText) {
                triggerPopupContext = nil
            }
        }
        .sheet(isPresented: isShowingPagePointerPermissionPrompt) {
            AccessibilityPermissionPromptView(controller: coordinator.webPointerOverlayController)
        }
        .alert(
            appString("Open this page in Safari?"),
            isPresented: isShowingPendingSafariNavigation,
            presenting: coordinator.webPointerOverlayController.pendingNavigation
        ) { _ in
            Button(appString("Open")) {
                Task { await coordinator.webPointerOverlayController.confirmPendingNavigation() }
            }
            Button(appString("Cancel"), role: .cancel) { coordinator.webPointerOverlayController.denyPendingNavigation() }
        } message: { pending in
            Text("\(pending.url.absoluteString) — \(pending.reason)")
        }
        .alert(
            appString("This page was blocked"),
            isPresented: isShowingBlockedNavigationWarning
        ) {
            Button(appString("OK"), role: .cancel) {}
        } message: {
            Text(coordinator.webPointerOverlayController.blockedNavigationWarning ?? "")
        }
        .alert(
            appString("Voice input isn't available"),
            isPresented: Binding(get: { voiceInputAlertMessage != nil }, set: { if !$0 { voiceInputAlertMessage = nil } }),
            presenting: voiceInputAlertMessage
        ) { _ in
            Button(appString("OK")) { voiceInputAlertMessage = nil }
        } message: { message in
            Text(message)
        }
        .alert(
            appString("Couldn't attach that document"),
            isPresented: Binding(get: { documentAttachmentAlertMessage != nil }, set: { if !$0 { documentAttachmentAlertMessage = nil } }),
            presenting: documentAttachmentAlertMessage
        ) { _ in
            Button(appString("OK")) { documentAttachmentAlertMessage = nil }
        } message: { message in
            Text(message)
        }
    }

    /// History/voice/read-aloud/attachment/equation/dictionary controls
    /// used to live in a bottom-aligned overlay beside `ChatView`, with
    /// fixed-width side gutters reserved so they'd never overlap
    /// ManifoldKit's own sealed composer/send button. That reservation
    /// spanned `ChatView`'s *full height*, not just the composer row, so
    /// the transcript above was narrowed margin-to-margin for no reason —
    /// moved to the toolbar instead (alongside the mode/language/model
    /// pickers) so `ChatView` can take the full window width with nothing
    /// reserved on either side.
    private var chatArea: some View {
        NavigationStack {
            PanelChatView(
                coordinator: coordinator,
                onRequestAttachment: { presentAttachmentPicker() },
                // In Website Helper the plan, or else the latest attached file, is what the assistant follows.
                instructionsFileName: selectedMode == .websiteHelper
                    ? (planProgressController.activePlan?.fileName ?? coordinator.attachedDocumentStore.documents.last?.fileName)
                    : nil,
                onClearInstructions: {
                    planProgressController.setActivePlan(nil)
                    Task { await coordinator.clearAttachedDocuments() }
                },
                emptyState: { emptySessionPlaceholder }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay(alignment: .topTrailing) {
            // The grade Homework Helper teaches at (shared with the kanji grade).
            if coordinator.selectedMode == .homeworkHelper, coordinator.selectedCustomModeID == nil {
                let badge = MathLevelGuide.badgeText(
                    for: shownGradeSetting ?? kanjiGradeLevelStore.setting,
                    detectedKanjiGrade: coordinator.detectedKanjiGrade
                )
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
                    .padding(8)
                    .accessibilityLabel(badge)
            }
        }
    }

    /// The language to greet in: the one in use, or the Mac's own before any is settled.
    private var greetingLanguage: SupportedLanguage {
        if let resolved = languageController.preference.resolvedLanguage { return resolved }
        return Locale.current.language.languageCode?.identifier == "ja" ? .japanese : .english
    }

    /// Replaces ManifoldKit's built-in empty-session placeholder via the
    /// sanctioned `.chatEmptyState(_:)` seam. It holds the greeting, the
    /// "how to start" text and ManifoldKit's plain "send a message" title.
    /// ManifoldKit already pads whatever this slot returns by roughly 48pt
    /// at the top (`ChatHistoryEmptyPlaceholder`'s `.padding(.top, 40)` plus
    /// the transcript scroll view's own `.padding(.vertical, 8)`), which is
    /// enough to clear the toolbar, so only a small extra gap is added here.
    private var emptySessionPlaceholder: some View {
        VStack(spacing: 12) {
            GreetingLineView(language: greetingLanguage) { language, timeOfDay in
                await coordinator.greeting(language: language, timeOfDay: timeOfDay)
            }
            EmptySessionSuggestionsView(suggestions: [])
            GettingStartedHintView(isAutoModeEnabled: coordinator.isAutoModeEnabled, mode: selectedMode)
        }
        // Positive on purpose: the greeting and instructions are taller than ManifoldKit's own
        // placeholder, so pulling them up (as the old negative padding did) put them under the toolbar.
        .padding(.top, 16)
    }

    /// Toggles the page-pointer overlay (`WebPointerOverlayController`).
    /// This is the overlay's *only* activation entry point — tapping it is
    /// the explicit user action that's allowed to ask for Accessibility
    /// permission; nothing else in this view, and no tool call the model
    /// makes, ever calls `activate()` on its own.
    private var pagePointerButton: some View {
        Button {
            if coordinator.webPointerOverlayController.isActive {
                coordinator.webPointerOverlayController.deactivate()
            } else {
                coordinator.webPointerOverlayController.activate()
            }
        } label: {
            Label(
                appString("Page Pointer"),
                systemImage: coordinator.webPointerOverlayController.isActive ? "hand.point.up.left.fill" : "hand.point.up.left"
            )
        }
        .accessibilityLabel(appString("Toggle page-pointer overlay"))
        .help(coordinator.webPointerOverlayController.isActive
            ? appString("Turn off page pointer")
            : appString("Turn on page pointer"))
    }

    /// Extracted to a separately-type-checked computed property — inlining
    /// this `Binding(get:set:)` directly into the `.sheet` modifier chain
    /// below pushed `body`'s already-large modifier chain past the type
    /// checker's time limit.
    private var isShowingPagePointerPermissionPrompt: Binding<Bool> {
        Binding<Bool>(
            get: { coordinator.webPointerOverlayController.state == .needsAccessibilityPermission },
            set: { isPresented in
                if !isPresented { coordinator.webPointerOverlayController.cancelPermissionPrompt() }
            }
        )
    }

    /// Same reasoning as `isShowingPagePointerPermissionPrompt` above.
    private var isShowingPendingSafariNavigation: Binding<Bool> {
        Binding<Bool>(
            get: { coordinator.webPointerOverlayController.pendingNavigation != nil },
            set: { isPresented in
                if !isPresented { coordinator.webPointerOverlayController.denyPendingNavigation() }
            }
        )
    }

    /// Same reasoning as `isShowingPendingSafariNavigation` above — kept
    /// as its own computed property (not inlined in the `.alert` call)
    /// so the body's modifier chain stays within the type checker's
    /// patience.
    private var isShowingBlockedNavigationWarning: Binding<Bool> {
        Binding<Bool>(
            get: { coordinator.webPointerOverlayController.blockedNavigationWarning != nil },
            set: { isPresented in
                if !isPresented { coordinator.webPointerOverlayController.dismissBlockedNavigationWarning() }
            }
        )
    }

    /// Wraps `coordinator.isAutoModeEnabled` directly rather than
    /// duplicating it in view-local `@State` — unlike `selectedMode`
    /// (gated on throughout this view, so it needs a local, bindable
    /// copy), nothing here reads the Auto flag except the picker itself.
    private var isAutoModeEnabledBinding: Binding<Bool> {
        Binding<Bool>(
            get: { coordinator.isAutoModeEnabled },
            set: { newValue in
                coordinator.setAutoModeEnabled(newValue)
                lastSelectedModeStore.setLastSelection(newValue ? .auto : .specific(selectedMode))
            }
        )
    }

    private var chatHistoryButton: some View {
        Button {
            isShowingChatHistory = true
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Chat history"))
        .help(appString("Chat history"))
    }

    /// Toggles `ReadAloudSettingsStore` (default off) — when on, each
    /// completed assistant reply is spoken aloud via `ChatReplySpeaker`
    /// (see `ReadAloudPostGenerationTask`). Sits next to the mic button so
    /// voice in and voice out are discoverable together.
    private var readAloudButton: some View {
        Button {
            coordinator.toggleReadAloud()
        } label: {
            Image(systemName: coordinator.isReadAloudEnabled ? "speaker.wave.2.fill" : "speaker.slash")
                .font(.title2)
                .foregroundStyle(coordinator.isReadAloudEnabled ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Read responses aloud"))
        .help(coordinator.isReadAloudEnabled
            ? appString("Stop reading responses aloud")
            : appString("Read responses aloud"))
    }

    /// Dictates in whichever language the toolbar's language selector is
    /// currently set to (plan: "voice input in both English and Japanese")
    /// — tap once to start speaking, tap again to stop. Speech is appended
    /// to whatever's already typed rather than replacing it.
    private var voiceInputButton: some View {
        Button {
            Task { await toggleVoiceInput() }
        } label: {
            Image(systemName: voiceInputCoordinator.isListening ? "mic.fill" : "mic")
                .font(.title2)
                .foregroundStyle(voiceInputCoordinator.isListening ? .red : .secondary)
                .symbolEffect(.pulse, isActive: voiceInputCoordinator.isListening)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Voice input"))
        .help(voiceInputCoordinator.isListening ? appString("Stop dictation") : appString("Start dictation"))
    }

    /// Opens the Equation Pad: draw math on the trackpad with a finger, or
    /// use its keypad, including long division and calculus notation
    /// `MathNotationConverter`'s plain-text phrasing can't express. Sits
    /// next to the other composer-adjacent buttons; highlighted while the
    /// pad window is open, same toggle convention as `voiceInputButton`.
    /// Opens the Scan Homework window (Homework Helper's page scanner).
    #if !NO_MUSIC
    /// Opens the Music window (Play Along, Learn to Write, Tune and the rest).
    private var musicButton: some View {
        Button {
            openWindow(id: AppWindowID.music)
        } label: {
            Label(appString("Music"), systemImage: "music.note")
        }
        .help(appString("Open the Music window: play along, learn to write music, tune, and find sheet music"))
        .accessibilityLabel(appString("Music"))
    }
    #endif

    private var homeworkScanButton: some View {
        Button {
            openWindow(id: "homework-scan")
        } label: {
            Image(systemName: "doc.viewfinder")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Scan homework page"))
        .help(appString("Scan a homework page with the camera or an iPhone and read its equations"))
    }

    /// The mode-specific buttons for the mode in effect right now, including when Auto's detection
    /// (or a custom mode) changed it out from under the picker.
    private var toolbarButtons: ModeToolbarButtons {
        ModeToolbarButtons(mode: selectedMode, isCustomModeActive: coordinator.selectedCustomModeID != nil)
    }

    private var isHomeworkHelperActive: Bool {
        coordinator.selectedMode == .homeworkHelper && coordinator.selectedCustomModeID == nil
    }

    private var equationInputButton: some View {
        Button {
            equationInputCoordinator.isPadOpen.toggle()
            if equationInputCoordinator.isPadOpen {
                openWindow(id: "equation-pad")
            }
        } label: {
            Image(systemName: "function")
                .font(.title2)
                .foregroundStyle(equationInputCoordinator.isPadOpen ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Equation input"))
        .help(equationInputCoordinator.isPadOpen
            ? appString("Close equation pad")
            : appString("Open equation pad"))
    }

    /// Opens the standalone word/kanji lookup window — a plain reference
    /// tool, not tied to any mode or draft, unlike the chat-trigger banner
    /// below.
    private var dictionaryLookupButton: some View {
        Button {
            openWindow(id: "dictionary-lookup")
        } label: {
            Image(systemName: "book.closed")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("Look up a word or kanji"))
        .help(appString("Look up a word or kanji"))
    }

    /// Opens the standalone window for viewing, adding, and editing what
    /// `UserPreferenceMemoryStore` has learned about the user — the same
    /// self-contained `openWindow(id:)` pattern as `dictionaryLookupButton`
    /// above.
    private var userPreferenceMemoryButton: some View {
        Button {
            openWindow(id: "user-preference-memory")
        } label: {
            Image(systemName: "brain.head.profile")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(appString("View learned preferences"))
        .help(appString("View learned preferences"))
    }

    /// A thin, bottom-right status line showing which mode Auto actually
    /// resolved the conversation to — kept out of the already-crowded
    /// toolbar (where the mode picker itself only ever shows "Auto") and
    /// placed as its own row below the chat area instead, so it never
    /// overlaps the input bar. Hidden entirely once a concrete mode is
    /// picked manually, since there's then nothing Auto-resolved to show.
    @ViewBuilder
    private var autoModeResolvedModeRow: some View {
        if coordinator.isAutoModeEnabled {
            let resolvedTitle = coordinator.selectedCustomModeID
                .flatMap { customModeStore.mode(id: $0)?.title }
                ?? selectedMode.displayName
            HStack {
                Spacer()
                Text(resolvedTitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel(appString("Auto picked \(resolvedTitle)"))
            }
            .padding(.trailing, 10)
            .padding(.bottom, 4)
        }
    }

    /// Appends dictated/equation text to whatever's already typed, the same
    /// "don't replace the draft" convention `toggleVoiceInput()` uses for
    /// speech — separated with a space unless the draft already ends in
    /// whitespace.
    private func appendToInputText(_ text: String) {
        let current = coordinator.viewModel.inputText
        if current.isEmpty || current.hasSuffix(" ") || current.hasSuffix("\n") {
            coordinator.viewModel.inputText = current + text
        } else {
            coordinator.viewModel.inputText = current + " " + text
        }
    }

    /// Shown only when `HomeworkAnswerPatternDetector` flags what's
    /// currently typed — never a standing affordance. `ChatView` has no
    /// pre-send hook (same limitation already noted for model routing), so
    /// this can only suggest the popup while she's still typing, not
    /// intercept the actual send.
    @ViewBuilder
    private var checkMyAnswerBanner: some View {
        if detectedCheckMyAnswerSplit != nil {
            HStack {
                Text(appString("This looks like a problem with an answer."))
                Spacer()
                Button(appString("Check it")) {
                    isShowingCheckMyAnswerPopup = true
                }
                .help(appString("Check your answer against the problem"))
            }
            .font(.callout)
            .padding(8)
            .background(.yellow.opacity(0.15))
        }
    }

    private func updateDetectedCheckMyAnswerSplit(for text: String) {
        guard selectedMode == .homeworkHelper, HomeworkAnswerPatternDetector.detects(text, language: languageController.languageForModelPrompt) else {
            detectedCheckMyAnswerSplit = nil
            return
        }
        detectedCheckMyAnswerSplit = HomeworkAnswerPatternDetector.split(text)
    }

    /// Shown whenever `MathNotationDetector` flags the current draft as
    /// plain-text math phrasing worth typesetting — a suggestion, not a
    /// standing affordance, and never a silent rewrite of what's typed:
    /// rewriting on every keystroke would mangle a draft mid-type (e.g.
    /// turning "x2" into "x²" before the user finishes typing "x25"). Same
    /// reasoning already applied to `checkMyAnswerBanner` — `ChatView` has
    /// no pre-send hook, so this can only offer the conversion while typing.
    @ViewBuilder
    private var mathNotationBanner: some View {
        if let detectedMathNotation {
            HStack {
                Text(appString("This looks like a math problem:"))
                Text(detectedMathNotation)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Button(appString("Convert")) {
                    coordinator.viewModel.inputText = detectedMathNotation
                    self.detectedMathNotation = nil
                }
                .help(appString("Replace your text with the math notation"))
            }
            .font(.callout)
            .padding(8)
            .background(.blue.opacity(0.12))
        }
    }

    private func updateDetectedMathNotation(for text: String) {
        // The Equation Pad already wrote a plain, parseable form (e.g.
        // `x^2`) deliberately chosen to be unambiguous for the model —
        // offering to "Convert" it again would just be offering to turn it
        // into `x²`, undoing that choice right after Insert made it.
        if let lastInserted = equationInputCoordinator.lastInsertedText, !lastInserted.isEmpty, text.contains(lastInserted) {
            detectedMathNotation = nil
            return
        }
        // Same for equations inserted from a scanned page.
        if !homeworkScanCoordinator.lastInsertedText.isEmpty, text.contains(homeworkScanCoordinator.lastInsertedText) {
            detectedMathNotation = nil
            return
        }
        guard MathNotationDetector.detects(text) else {
            detectedMathNotation = nil
            return
        }
        let converted = MathNotationConverter.convert(text)
        detectedMathNotation = converted != text ? converted : nil
    }

    /// Advisory only, same "ChatView has no pre-send hook" limitation as
    /// every other banner here — this can warn while someone's typing,
    /// never actually block the Send button, which ManifoldKit owns.
    /// Debounced (same 600ms-after-typing-stops shape as
    /// `ChatRuntimeCoordinator.handleInputTextChanged`'s routing
    /// debounce) since, unlike the other detectors above, this one calls
    /// a model rather than running a cheap local regex.
    @ViewBuilder
    private var promptSafetyBanner: some View {
        if let promptSafetyWarning {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(promptSafetyWarning)
                    .font(.callout)
                Spacer()
                Button(appString("Dismiss")) {
                    self.promptSafetyWarning = nil
                }
                .help(appString("Hide this warning"))
            }
            .padding(8)
            .background(.orange.opacity(0.12))
        }
    }

    private func updateDetectedPromptSafety(for text: String) {
        promptSafetyCheckTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 12 else {
            promptSafetyWarning = nil
            return
        }
        promptSafetyCheckTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let verdict = await promptSafetyChecker.check(text: trimmed, ageRangeDescription: declaredAgeRangeProvider.effectiveContentContext)
            guard !Task.isCancelled else { return }
            if let verdict, !verdict.isSafe {
                promptSafetyWarning = verdict.reason.isEmpty
                    ? appString("This message may not be appropriate — consider rephrasing before sending.")
                    : verdict.reason
            } else {
                promptSafetyWarning = nil
            }
        }
    }

    /// Shown whenever `ChatTriggerDetector` matches the current draft
    /// against every built-in and custom trigger — same "suggest, never
    /// auto-send" banner convention as `mathNotationBanner`/
    /// `checkMyAnswerBanner`.
    @ViewBuilder
    private var chatTriggerBanner: some View {
        if let detectedChatTrigger {
            HStack {
                Text(bannerLabel(for: detectedChatTrigger))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if isRunningChatTrigger {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    if chatTriggerFailed {
                        Text(appString("Couldn't do that."))
                            .foregroundStyle(.secondary)
                    }
                    Button(chatTriggerFailed ? appString("Retry") : bannerButtonTitle(for: detectedChatTrigger)) {
                        Task { await runChatTrigger(detectedChatTrigger) }
                    }
                    .help(chatTriggerFailed ? appString("Try the action again") : bannerButtonHelp(for: detectedChatTrigger))
                }
            }
            .font(.callout)
            .padding(8)
            .background(.green.opacity(0.12))
        }
    }

    private func bannerLabel(for match: ChatTriggerMatch) -> String {
        switch match {
        case .lastResponse(let trigger) where trigger.kind == .statusCheck || trigger.kind == .statusCheckResults:
            return trigger.action.summary
        case .lastResponse(let trigger) where trigger.kind == .custom:
            return appString("\(trigger.action.summary) — put the prompt in")
        case .specificText(let trigger, let text) where trigger.kind == .custom:
            return "\(trigger.action.summary): \"\(text)\""
        case .lastResponse(let trigger):
            return appString("\(trigger.action.summary) — last response")
        case .specificText(let trigger, let text):
            return "\(trigger.action.summary): \"\(text)\""
        }
    }

    private func bannerButtonTitle(for match: ChatTriggerMatch) -> String {
        switch match {
        case .lastResponse(let trigger) where trigger.kind == .statusCheck: return appString("Run")
        case .lastResponse(let trigger) where trigger.kind == .statusCheckResults: return appString("Show")
        case .lastResponse(let trigger) where trigger.kind == .custom: return appString("Insert")
        case .specificText(let trigger, _) where trigger.kind == .custom: return appString("Insert")
        case .lastResponse: return appString("Show")
        case .specificText: return appString("Convert")
        }
    }

    /// The tooltip for the trigger banner's button, matching `bannerButtonTitle(for:)`.
    private func bannerButtonHelp(for match: ChatTriggerMatch) -> String {
        switch match {
        case .lastResponse(let trigger) where trigger.kind == .statusCheck: return appString("Run the status check")
        case .lastResponse(let trigger) where trigger.kind == .statusCheckResults: return appString("Show the result in a pop-up")
        case .lastResponse(let trigger) where trigger.kind == .custom: return appString("Insert the saved text into your message")
        case .specificText(let trigger, _) where trigger.kind == .custom: return appString("Insert the saved text into your message")
        case .lastResponse: return appString("Show the result in a pop-up")
        case .specificText: return appString("Convert your text as suggested")
        }
    }

    private func updateDetectedChatTrigger(for text: String) {
        detectedChatTrigger = ChatTriggerDetector.match(text, triggers: chatTriggerSettings.allTriggers)
        chatTriggerFailed = false
    }

    /// Runs the matched trigger. A kanji-lookup trigger in Homework Helper
    /// never calls `chatTriggerActionRunner` at all — see
    /// `KanjiLookupModeBehavior`'s header for why this mode rephrases into
    /// a normal chat turn asking to be taught the lookup method, instead
    /// of answering directly.
    private func runChatTrigger(_ match: ChatTriggerMatch) async {
        // A custom trigger is a shortcut: the banner button puts its prompt in the box to review.
        if case .lastResponse(let trigger) = match, trigger.kind == .custom,
           let expanded = CustomTriggerExpander.expansion(for: trigger.phrases[0], triggers: [trigger]) {
            coordinator.viewModel.inputText = expanded
            detectedChatTrigger = nil
            return
        }
        if case .specificText(let trigger, let text) = match, trigger.kind == .custom,
           let expanded = CustomTriggerExpander.expansion(for: "\(trigger.phrases[0]): \(text)", triggers: [trigger]) {
            coordinator.viewModel.inputText = expanded
            detectedChatTrigger = nil
            return
        }
        switch match {
        case .lastResponse(let trigger) where trigger.kind == .statusCheck,
             .specificText(let trigger, _) where trigger.kind == .statusCheck:
            await runStatusCheck()
            return
        case .lastResponse(let trigger) where trigger.kind == .statusCheckResults,
             .specificText(let trigger, _) where trigger.kind == .statusCheckResults:
            await showLastStatusCheckResults()
            return
        default:
            break
        }
        switch match {
        case .specificText(let trigger, let text):
            if trigger.kind == .kanjiLookup, case .teachLookupMethod(let prompt) = KanjiLookupModeBehavior.behavior(for: selectedMode, lookupSubject: "\"\(text)\"") {
                coordinator.viewModel.inputText = prompt
                detectedChatTrigger = nil
                return
            }
            isRunningChatTrigger = true
            chatTriggerFailed = false
            let result = await chatTriggerActionRunner.run(action: trigger.action, kind: trigger.kind, on: text)
            isRunningChatTrigger = false
            if let result {
                coordinator.viewModel.inputText = result
                detectedChatTrigger = nil
            } else {
                chatTriggerFailed = true
            }

        case .lastResponse(let trigger):
            if trigger.kind == .kanjiLookup, case .teachLookupMethod(let prompt) = KanjiLookupModeBehavior.behavior(for: selectedMode, lookupSubject: appString("the kanji in my last message")) {
                coordinator.viewModel.inputText = prompt
                detectedChatTrigger = nil
                return
            }
            guard let lastReply = coordinator.viewModel.messages.last(where: { $0.role == .assistant })?.content, !lastReply.isEmpty else {
                chatTriggerFailed = true
                return
            }
            triggerPopupContext = TriggerPopupContext(action: trigger.action, kind: trigger.kind, sourceText: lastReply)
        }
    }

    /// The "status check" trigger: tests the models (local, then any cloud
    /// connector that is set up), the internet and web search. While the chat
    /// is idle each step is listed live in the thinking view as it is tested;
    /// when the chat is busy the thinking view belongs to the running turn, so
    /// only the finished list in the result sheet is shown.
    private func runStatusCheck() async {
        isRunningChatTrigger = true
        let isChatBusy = coordinator.viewModel.isGenerating || coordinator.isPanelTurnInFlight
        let reporter = coordinator.ensembleStatusReporter
        if !isChatBusy { reporter.beginPanel() }
        let runner = StatusCheckRunner(probe: LiveStatusCheckProbe())
        let steps = await runner.run(
            isChatBusy: isChatBusy,
            cloudServices: ConnectorAvailability().enabledReadyCloudServices(),
            isWebSearchAllowedInMode: coordinator.isWebSearchCurrentlyAllowed
        ) { step in
            guard !isChatBusy else { return }
            await MainActor.run {
                reporter.append(note: EnsembleAgentNote(kind: .status, title: step.title, text: step.line, service: step.service))
            }
        }
        if !isChatBusy { reporter.endPanel() }
        isRunningChatTrigger = false
        detectedChatTrigger = nil
        // The phrase was a command, not a message — don't leave it in the draft.
        coordinator.viewModel.inputText = ""
        coordinator.statusCheckHistory.lastSteps = steps
        statusCheckSteps = steps
    }

    /// "status check results": shows the last check again, or runs one if
    /// none has been run yet this session. Never goes to a model — a model
    /// has no way to know the results.
    private func showLastStatusCheckResults() async {
        guard let lastStatusCheckSteps = coordinator.statusCheckHistory.lastSteps else {
            await runStatusCheck()
            return
        }
        detectedChatTrigger = nil
        coordinator.viewModel.inputText = ""
        statusCheckSteps = lastStatusCheckSteps
    }

    private func toggleVoiceInput() async {
        await voiceInputCoordinator.toggleListening(
            language: languageController.languageForModelPrompt,
            basePrefix: coordinator.viewModel.inputText
        ) { updatedText in
            coordinator.viewModel.inputText = updatedText
        }
        if voiceInputCoordinator.isListening {
            openWindow(id: "dictation")
        } else {
            dismissWindow(id: "dictation")
        }
        switch voiceInputCoordinator.state {
        case .permissionDenied:
            voiceInputAlertMessage = appString("SakuraAgent needs microphone and speech recognition access. Enable it in System Settings > Privacy & Security.")
        case .unavailable:
            voiceInputAlertMessage = appString("Speech recognition isn't available right now. Check your internet connection and try again.")
        case .failed(let message):
            voiceInputAlertMessage = appString("Voice input stopped unexpectedly: \(message)")
        case .idle, .requestingPermission, .listening:
            break
        }
    }

    private var markdownContentType: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }

    /// Both file pickers use `NSOpenPanel` rather than SwiftUI's `.fileImporter`: SwiftUI does not
    /// reliably present several importers in one view tree (the chat composer has its own), and
    /// the buttons silently did nothing.
    /// The one attach picker, opened by both the composer's paperclip and the toolbar button.
    private func presentAttachmentPicker() {
        presentOpenPanel(allowedContentTypes: AttachedDocumentTextReader.pickerContentTypes, onPick: { attachPickedFile($0) })
    }

    /// Images are staged on the draft; anything else is read as a document (see `PickedAttachment`).
    private func attachPickedFile(_ url: URL) {
        switch PickedAttachment.classify(url) {
        case .document:
            handleDocumentAttachmentImport(.success(url))
        case .image(let mimeType):
            let viewModel = coordinator.viewModel
            let accessed = url.startAccessingSecurityScopedResource()
            Task {
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? await Task.detached(priority: .userInitiated, operation: { try Data(contentsOf: url) }).value {
                    viewModel.attachImage(data, mimeType: mimeType)
                }
            }
        }
    }

    private func presentPlanPicker() {
        presentOpenPanel(allowedContentTypes: [markdownContentType, .plainText], onPick: { handlePlanImportResult(.success($0)) })
    }

    private func presentOpenPanel(allowedContentTypes: [UTType], onPick: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = allowedContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            onPick(url)
        }
    }

    @ViewBuilder
    private var modelPickerMenu: some View {
        Menu {
            modelPickerRow(title: appString("Auto"), isSelected: coordinator.pinnedModelName == nil && coordinator.activeCloudMainService == nil) {
                coordinator.pinModel(nil)
            }
            ForEach(installedModelNames, id: \.self) { name in
                modelPickerRow(title: name, isSelected: coordinator.pinnedModelName == name && coordinator.activeCloudMainService == nil) {
                    coordinator.pinModel(name)
                }
            }
            // Cloud models are only offered when a connector is enabled AND this
            // mode allows cloud; picking one is always an explicit choice.
            if !coordinator.cloudMainModelChoices.isEmpty {
                Divider()
                Section(appString("Cloud — sends your chat off this Mac")) {
                    ForEach(coordinator.cloudMainModelChoices) { service in
                        modelPickerRow(title: service.displayName, isSelected: coordinator.activeCloudMainService == service) {
                            coordinator.selectCloudMainModel(service)
                        }
                    }
                }
            }
        } label: {
            if let cloudService = coordinator.activeCloudMainService {
                Label(cloudService.shortName, systemImage: cloudService.symbolName).foregroundStyle(.orange)
            } else {
                Label(coordinator.pinnedModelName ?? appString("Auto"), systemImage: "cpu")
            }
        }
        .help(appString("Choose which AI model answers your messages"))
        .accessibilityLabel(appString("Model"))
    }

    private func modelPickerRow(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func refreshInstalledModelNames() async {
        switch await OllamaServiceHealthChecker().checkHealth() {
        case .reachable(let names):
            installedModelNames = names
        case .unreachable:
            break
        }
    }

    /// The Website Helper's level: how much hand-holding to give. The assistant still adapts within
    /// the chosen level as it sees how comfortable the user is.
    private var websiteHelperLevelMenu: some View {
        Menu {
            Picker(appString("Level"), selection: Binding(
                get: { coordinator.websiteHelperLevel },
                set: { coordinator.setWebsiteHelperLevel($0) }
            )) {
                ForEach(WebsiteHelperLevel.allCases) { level in
                    Label(level.displayName, systemImage: level.systemImage)
                        .help(level.summary)
                        .tag(level)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(coordinator.websiteHelperLevel.displayName, systemImage: coordinator.websiteHelperLevel.systemImage)
        }
        .help(appString("How much help you want: \(coordinator.websiteHelperLevel.summary)"))
        .accessibilityLabel(appString("Helper level"))
    }

    /// The Guide panel's Start / Go to / Revisit: updates the progress, then asks the assistant to
    /// carry on from that step.
    private func startGuideStep(_ step: WebsitePlanStep) {
        let wasComplete = planProgressController.activePlan?.status(of: step) == .completed
        planProgressController.startStep(step.id)
        sendGuideMessage(GuideNavigationPrompt.start(
            stepTitle: step.title,
            isRevisit: wasComplete,
            language: languageController.languageForModelPrompt
        ))
    }

    /// The Guide panel's "Done, next step".
    private func finishGuideStep(_ step: WebsitePlanStep) {
        planProgressController.completeStep(step.id)
        sendGuideMessage(GuideNavigationPrompt.finished(
            stepTitle: step.title,
            language: languageController.languageForModelPrompt
        ))
    }

    /// Sends `text` as the user's message, unless the chat is busy or has a half-written draft — the
    /// progress is already updated, so nothing is lost by staying quiet.
    private func sendGuideMessage(_ text: String) {
        // The prompt must see the new progress before the message goes out.
        coordinator.applyModeAndLanguage()
        let viewModel = coordinator.viewModel
        guard viewModel.isModelLoaded,
              !viewModel.isGenerating,
              !coordinator.isPanelTurnInFlight,
              viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        viewModel.inputText = text
        Task { await coordinator.sendWithPanel() }
    }

    /// Opens automatically when a plan is loaded in Website Helper mode and
    /// hides in other modes (plan: "Floating checklist window opens
    /// automatically when a plan is loaded in Website Helper mode and
    /// closes or hides in other modes; main window and floating window
    /// share one plan state").
    private func updateFloatingChecklistVisibility() {
        guard selectedMode == .websiteHelper, planProgressController.activePlan != nil else {
            floatingChecklistController.hide()
            return
        }
        floatingChecklistController.setContent {
            FloatingChecklistHostView(
                progressController: planProgressController,
                hoverViewModel: hoverViewModel,
                guidanceGenerator: StepGuidanceGenerator(),
                language: { languageController.languageForModelPrompt }
            )
        }
        floatingChecklistController.show()
    }

    /// ManifoldKit's `ChatInputBar` only binds plain Return to inserting a
    /// newline in the composer — only Cmd+Return (or clicking the send
    /// button) actually submits. `ChatView` doesn't expose a pre-send hook
    /// to change that from here, so this local event monitor restores the
    /// usual chat-app convention (plain Return sends; Shift/Option/Control
    /// + Return still inserts a newline) without touching ManifoldKit.
    private func installReturnKeySendMonitor() {
        guard returnKeySendMonitor == nil else { return }
        returnKeySendMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard shouldSendOnReturnKeyPress(event) else { return event }
            Task { await coordinator.sendWithPanel() }
            return nil
        }
    }

    private func removeReturnKeySendMonitor() {
        guard let monitor = returnKeySendMonitor else { return }
        NSEvent.removeMonitor(monitor)
        returnKeySendMonitor = nil
    }

    /// Mirrors `ChatInputBar.canSend`, minus the internal `hasDraftContent`
    /// check it can't see from outside ManifoldKit — `inputText` alone is
    /// public, so an attachment-only draft with no typed text falls back to
    /// the send button rather than this shortcut.
    private func shouldSendOnReturnKeyPress(_ event: NSEvent) -> Bool {
        guard event.keyCode == 36 else { return false } // Return
        guard event.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty else { return false }
        guard !isShowingSettings, !isShowingCheckMyAnswerPopup, !isShowingChatHistory else { return false }
        guard NSApp.keyWindow?.firstResponder is NSTextView else { return false }
        let viewModel = coordinator.viewModel
        return viewModel.activeSession != nil
            && viewModel.isModelLoaded
            && !viewModel.isGenerating
            && !viewModel.isLoading
            && !viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Uploads a plan file for the Website Helper. Every failure is reported in an alert; nothing is
    /// dropped silently.
    private func handlePlanImportResult(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            documentAttachmentAlertMessage = error.localizedDescription
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else {
                documentAttachmentAlertMessage = appString("Couldn't access that file.")
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            switch WebsitePlanFileLoader().loadPlan(from: url) {
            case .success(let plan):
                applyPlan(plan)
            case .failure(let error):
                documentAttachmentAlertMessage = error.message
            }
        }
    }

    /// Makes `plan` the checklist the Website Helper follows. The "Using this file for instructions"
    /// line above the composer reflects it.
    private func applyPlan(_ plan: WebsitePlan) {
        planProgressController.setActivePlan(plan)
        updateFloatingChecklistVisibility()
    }

    /// Reads the picked document's text and attaches it as reference material for the model. Nothing
    /// is added to the draft; the composer shows the file as a chip instead.
    private func handleDocumentAttachmentImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            documentAttachmentAlertMessage = error.localizedDescription
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else {
                documentAttachmentAlertMessage = appString("Couldn't access that file.")
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let text = AttachedDocumentTextReader().readText(from: url) else {
                documentAttachmentAlertMessage = appString("Couldn't read text from that file. Supported: text, Markdown, Pages, Word, RTF, PDF, HTML, code and math documents.")
                return
            }
            // Kept for Website Helper: if the model decides (via `import_attached_document_as_plan`)
            // this reads as a checklist of steps rather than reference material,
            // `PlanDocumentToolSource` parses this exact text through `MarkdownPlanImporter`.
            coordinator.attachedPlanCandidateStore.setLatestAttachment(fileName: url.lastPathComponent, text: text)
            // The document is reference material, not chat text: the full text goes to the store, the
            // system prompt names it, and the model reads it with its document tools on demand.
            Task { await coordinator.attachDocument(fileName: url.lastPathComponent, text: text) }
            // In the Website Helper a file that is laid out as a plan (headings with - [ ] steps) is
            // the user's instructions, the same as Upload Plan; any other file stays reference material.
            if selectedMode == .websiteHelper,
               case .success(let plan) = WebsitePlanFileLoader().loadPlan(fromText: text, fileName: url.lastPathComponent) {
                applyPlan(plan)
            }
        }
    }
}

/// As the chat explains a math walkthrough, the Math Steps panel reveals each
/// step line the explanation reaches. A separate modifier keeps the main
/// view's `body` simple enough to type-check.
private struct MathStepRevealModifier: ViewModifier {
    let coordinator: ChatRuntimeCoordinator
    let store: VisualSearchStore

    private var latestAssistantReply: String {
        coordinator.viewModel.messages.last(where: { $0.role == .assistant })?.content ?? ""
    }

    func body(content: Content) -> some View {
        content.onChange(of: latestAssistantReply) { _, reply in
            store.updateRevealedSteps(fromReply: reply)
        }
    }
}
