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

    @State private var showModelManagement = false
    @State private var selectedMode: AssistantMode = .generalHelper
    @State private var isShowingPlanImporter = false
    @State private var isShowingSettings = false
    @State private var installedModelNames: [String] = []
    @State private var hoverViewModel = ChecklistItemHoverGuidanceViewModel()

    var body: some View {
        VStack(spacing: 0) {
            OllamaConnectionBannerView(monitor: connectionMonitor)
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
        }
        .onChange(of: planProgressController.activePlan?.id) { _, _ in
            updateFloatingChecklistVisibility()
        }
        .fileImporter(isPresented: $isShowingPlanImporter, allowedContentTypes: [markdownContentType]) { result in
            handlePlanImportResult(result)
        }
        .sheet(isPresented: $isShowingSettings) {
            SakuraAgentSettingsView(webSearchSettings: webSearchSettings, updateCheckCoordinator: updateCheckCoordinator) {
                Task {
                    coordinator.applyModeAndLanguage()
                    await coordinator.installToolSources()
                }
            }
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
