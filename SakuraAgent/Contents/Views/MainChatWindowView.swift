import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import ManifoldKit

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

    @State private var showModelManagement = false
    @State private var selectedMode: AssistantMode = .generalHelper
    @State private var isShowingPlanImporter = false
    @State private var isShowingSettings = false
    @State private var installedModelNames: [String] = []
    @State private var hoverViewModel = ChecklistItemHoverGuidanceViewModel()
    @State private var voiceInputCoordinator = VoiceInputCoordinator(engine: SFSpeechRecognitionEngine())
    @State private var voiceInputAlertMessage: String?
    @State private var detectedCheckMyAnswerSplit: HomeworkAnswerSplit?
    @State private var isShowingCheckMyAnswerPopup = false

    var body: some View {
        VStack(spacing: 0) {
            OllamaConnectionBannerView(monitor: connectionMonitor)
            checkMyAnswerBanner
            NavigationStack {
                ChatView(showModelManagement: $showModelManagement)
            }
        }
        .environment(coordinator.viewModel)
        .modelContainer(coordinator.bootstrap.modelContainer)
        .toolbar {
            ToolbarItemGroup {
                AssistantModeSelector(selectedMode: $selectedMode)
                LanguageSelectorView(controller: languageController)
                modelPickerMenu
                voiceInputButton
                Button {
                    isShowingPlanImporter = true
                } label: {
                    Label(String(localized: "Upload Plan"), systemImage: "doc.badge.plus")
                }
                .accessibilityLabel(String(localized: "Upload Plan"))
                if selectedMode == .websiteHelper {
                    Button {
                        floatingChecklistController.toggleVisibility()
                    } label: {
                        Label(String(localized: "Checklist"), systemImage: "checklist")
                    }
                    .accessibilityLabel(String(localized: "Toggle floating checklist"))
                }
                Button {
                    isShowingSettings = true
                } label: {
                    Label(String(localized: "Settings"), systemImage: "gear")
                }
                .accessibilityLabel(String(localized: "Settings"))
            }
        }
        .task {
            await refreshInstalledModelNames()
            connectionMonitor.startMonitoring()
            GlobalChecklistShortcut.register {
                floatingChecklistController.toggleVisibility()
            }
        }
        .onDisappear {
            connectionMonitor.stopMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: .sakuraAgentShowSettings)) { _ in
            isShowingSettings = true
        }
        .onChange(of: selectedMode) { _, newMode in
            Task {
                await coordinator.setMode(newMode)
                updateFloatingChecklistVisibility()
            }
        }
        .onChange(of: languageController.preference) { _, _ in
            coordinator.applyModeAndLanguage()
        }
        .onChange(of: coordinator.viewModel.inputText) { _, newText in
            coordinator.handleInputTextChanged(newText, installedModelNames: installedModelNames)
            updateDetectedCheckMyAnswerSplit(for: newText)
            // Covers both typed and dictated input — `VoiceInputCoordinator`
            // writes transcription results into this same `inputText`
            // property (see `toggleVoiceInput()` below), so one hook
            // handles automatic Japanese detection for both input paths.
            languageController.handleUserInput(newText)
        }
        .onChange(of: planProgressController.activePlan?.id) { _, _ in
            updateFloatingChecklistVisibility()
        }
        .fileImporter(isPresented: $isShowingPlanImporter, allowedContentTypes: [markdownContentType]) { result in
            handlePlanImportResult(result)
        }
        .sheet(isPresented: $isShowingSettings) {
            SakuraAgentSettingsView(
                webSearchSettings: webSearchSettings,
                updateCheckCoordinator: updateCheckCoordinator,
                kanjiGradeLevelStore: kanjiGradeLevelStore
            ) {
                Task {
                    coordinator.applyModeAndLanguage()
                    await coordinator.installToolSources()
                    coordinator.reapplyOllamaServerAddress()
                }
            }
        }
        .sheet(isPresented: $isShowingCheckMyAnswerPopup) {
            if let split = detectedCheckMyAnswerSplit {
                HomeworkAnswerCheckPopupView(split: split, language: languageController.languageForModelPrompt) {
                    isShowingCheckMyAnswerPopup = false
                }
            }
        }
        .alert(
            String(localized: "Voice input isn't available"),
            isPresented: Binding(get: { voiceInputAlertMessage != nil }, set: { if !$0 { voiceInputAlertMessage = nil } }),
            presenting: voiceInputAlertMessage
        ) { _ in
            Button(String(localized: "OK")) { voiceInputAlertMessage = nil }
        } message: { message in
            Text(message)
        }
    }

    /// Dictates in whichever language the toolbar's language selector is
    /// currently set to (plan: "voice input in both English and Japanese")
    /// — tap once to start speaking, tap again to stop. Speech is appended
    /// to whatever's already typed rather than replacing it.
    @ViewBuilder
    private var voiceInputButton: some View {
        Button {
            Task { await toggleVoiceInput() }
        } label: {
            Label(String(localized: "Voice Input"), systemImage: voiceInputCoordinator.isListening ? "mic.fill" : "mic")
                .foregroundStyle(voiceInputCoordinator.isListening ? .red : .primary)
                .symbolEffect(.pulse, isActive: voiceInputCoordinator.isListening)
        }
        .accessibilityLabel(String(localized: "Voice input"))
        .help(voiceInputCoordinator.isListening ? String(localized: "Stop dictation") : String(localized: "Start dictation"))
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
                Text(String(localized: "This looks like a problem with an answer."))
                Spacer()
                Button(String(localized: "Check it")) {
                    isShowingCheckMyAnswerPopup = true
                }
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

    private func toggleVoiceInput() async {
        await voiceInputCoordinator.toggleListening(
            language: languageController.languageForModelPrompt,
            basePrefix: coordinator.viewModel.inputText
        ) { updatedText in
            coordinator.viewModel.inputText = updatedText
        }
        switch voiceInputCoordinator.state {
        case .permissionDenied:
            voiceInputAlertMessage = String(localized: "SakuraAgent needs microphone and speech recognition access. Enable it in System Settings > Privacy & Security.")
        case .unavailable:
            voiceInputAlertMessage = String(localized: "Speech recognition isn't available right now. Check your internet connection and try again.")
        case .failed(let message):
            voiceInputAlertMessage = String(localized: "Voice input stopped unexpectedly: \(message)")
        case .idle, .requestingPermission, .listening:
            break
        }
    }

    private var markdownContentType: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }

    @ViewBuilder
    private var modelPickerMenu: some View {
        Menu {
            Button(String(localized: "Auto")) { coordinator.pinModel(nil) }
            ForEach(installedModelNames, id: \.self) { name in
                Button(name) { coordinator.pinModel(name) }
            }
        } label: {
            Label(coordinator.pinnedModelName ?? String(localized: "Auto"), systemImage: "cpu")
        }
        .accessibilityLabel(String(localized: "Model"))
    }

    private func refreshInstalledModelNames() async {
        switch await OllamaServiceHealthChecker().checkHealth() {
        case .reachable(let names):
            installedModelNames = names
        case .unreachable:
            break
        }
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

    private func handlePlanImportResult(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        guard
            let text = try? String(contentsOf: url, encoding: .utf8),
            let plan = try? MarkdownPlanImporter().importPlan(markdownText: text, fileName: url.lastPathComponent)
        else { return }
        planProgressController.setActivePlan(plan)
        updateFloatingChecklistVisibility()
    }
}
