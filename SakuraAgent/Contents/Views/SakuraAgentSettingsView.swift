import SwiftUI

/// Settings sheet (plan: "Settings: web search on/off per mode, search
/// provider... and source links in chat" plus "a 'Check for Ollama and
/// model updates' action"). Also hosts the Ollama server address, the
/// currently available models, an "install a model" action, and the
/// Japanese-output kanji grade-level restriction. Source-link display
/// lives in the chat transcript itself (ManifoldKit renders tool-result
/// citations inline); there's no separate setting for it here.
struct SakuraAgentSettingsView: View {
    let webSearchSettings: WebSearchSettingsStore
    let updateCheckCoordinator: UpdateCheckCoordinator
    let kanjiGradeLevelStore: KanjiGradeLevelStore
    var onSettingsChanged: () -> Void = {}

    @State private var isWebsiteHelperSearchEnabled: Bool
    @State private var isGeneralHelperSearchEnabled: Bool
    @State private var isHomeworkHelperSearchEnabled: Bool
    @State private var searxngBaseURLText: String
    @State private var kanjiGradeLevel: KanjiGradeLevel
    @State private var ollamaBaseURLText: String
    @State private var kanjiSourceURLText: String
    @State private var installedModelNames: [String] = []
    @State private var isCheckingModels = false
    @State private var isEnsembleEnabled: Bool
    @State private var isEnsembleThinkingVisible: Bool

    private let ollamaServerSettings = OllamaServerSettingsStore()
    private let kanjiSourceSettings = KyoikuKanjiSourceSettingsStore()
    private let ensembleSettings = EnsembleSettingsStore()

    init(
        webSearchSettings: WebSearchSettingsStore,
        updateCheckCoordinator: UpdateCheckCoordinator,
        kanjiGradeLevelStore: KanjiGradeLevelStore,
        onSettingsChanged: @escaping () -> Void = {}
    ) {
        self.webSearchSettings = webSearchSettings
        self.updateCheckCoordinator = updateCheckCoordinator
        self.kanjiGradeLevelStore = kanjiGradeLevelStore
        self.onSettingsChanged = onSettingsChanged
        _isWebsiteHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .websiteHelper))
        _isGeneralHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .generalHelper))
        _isHomeworkHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .homeworkHelper))
        _searxngBaseURLText = State(initialValue: webSearchSettings.searxngBaseURL.absoluteString)
        _kanjiGradeLevel = State(initialValue: kanjiGradeLevelStore.gradeLevel)
        _ollamaBaseURLText = State(initialValue: OllamaServerSettingsStore().baseURL.absoluteString)
        _kanjiSourceURLText = State(initialValue: KyoikuKanjiSourceSettingsStore().primaryURL.absoluteString)
        _isEnsembleEnabled = State(initialValue: EnsembleSettingsStore().isEnabled)
        _isEnsembleThinkingVisible = State(initialValue: EnsembleSettingsStore().isThinkingVisible)
    }

    var body: some View {
        Form {
            Section(String(localized: "Web Search")) {
                Toggle(AssistantMode.websiteHelper.displayName, isOn: $isWebsiteHelperSearchEnabled)
                Toggle(AssistantMode.generalHelper.displayName, isOn: $isGeneralHelperSearchEnabled)
                Toggle(AssistantMode.homeworkHelper.displayName, isOn: $isHomeworkHelperSearchEnabled)
                TextField(String(localized: "SearXNG address"), text: $searxngBaseURLText)
                    .onSubmit(saveSearxngBaseURL)
            }
            Section(String(localized: "Japanese Output")) {
                Picker(String(localized: "Kanji level"), selection: $kanjiGradeLevel) {
                    ForEach(KanjiGradeLevel.allCases, id: \.self) { level in
                        Text(level.displayName).tag(level)
                    }
                }
                TextField(String(localized: "Kanji list source"), text: $kanjiSourceURLText)
                    .onSubmit(saveKanjiSourceURL)
                LabeledContent(String(localized: "Fallback source")) {
                    Text(KyoikuKanjiFetcher.secondarySourceURL.absoluteString)
                }
                .foregroundStyle(.secondary)
                .disabled(true)
            }
            Section(String(localized: "Ensemble")) {
                Toggle(String(localized: "Double-check answers with a second model"), isOn: $isEnsembleEnabled)
                Toggle(String(localized: "Show what Ensemble is checking"), isOn: $isEnsembleThinkingVisible)
                MathToolsRow()
            }
            Section(String(localized: "Ollama Server")) {
                TextField(String(localized: "Server address"), text: $ollamaBaseURLText)
                    .onSubmit(saveOllamaBaseURL)
                availableModelsRow
                installModelMenu
                UpdateCheckConsoleView(coordinator: updateCheckCoordinator)
            }
        }
        .padding()
        .frame(minWidth: 360, minHeight: 440)
        .task {
            await refreshInstalledModelNames()
        }
        .onChange(of: isWebsiteHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .websiteHelper)
            onSettingsChanged()
        }
        .onChange(of: isGeneralHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .generalHelper)
            onSettingsChanged()
        }
        .onChange(of: isHomeworkHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .homeworkHelper)
            onSettingsChanged()
        }
        .onChange(of: kanjiGradeLevel) { _, newValue in
            kanjiGradeLevelStore.gradeLevel = newValue
            onSettingsChanged()
        }
        .onChange(of: isEnsembleEnabled) { _, newValue in
            ensembleSettings.setIsEnabled(newValue)
            onSettingsChanged()
        }
        .onChange(of: isEnsembleThinkingVisible) { _, newValue in
            ensembleSettings.setIsThinkingVisible(newValue)
            onSettingsChanged()
        }
    }

    @ViewBuilder
    private var availableModelsRow: some View {
        if isCheckingModels {
            ProgressView(String(localized: "Checking..."))
        } else if installedModelNames.isEmpty {
            Text(String(localized: "No models found — check the server address."))
                .foregroundStyle(.secondary)
        } else {
            DisclosureGroup(String(localized: "Available models (\(installedModelNames.count))")) {
                ForEach(installedModelNames, id: \.self) { name in
                    Text(name)
                }
            }
        }
    }

    /// Only offers models from `RequiredModelManifest`'s optional list that
    /// aren't already installed — `AllowlistedCommandRunner` only ever
    /// pulls a manifest-listed name, so this menu can never offer (and the
    /// user can never type) a name that would be rejected.
    @ViewBuilder
    private var installModelMenu: some View {
        let notYetInstalled = updateCheckCoordinator.manifest.optionalModelNames.filter { !installedModelNames.contains($0) }
        if !notYetInstalled.isEmpty {
            Menu(String(localized: "Install a model")) {
                ForEach(notYetInstalled, id: \.self) { name in
                    Button(name) {
                        updateCheckCoordinator.installOptionalModel(name)
                    }
                }
            }
        }
    }

    private func refreshInstalledModelNames() async {
        isCheckingModels = true
        defer { isCheckingModels = false }
        switch await OllamaServiceHealthChecker().checkHealth() {
        case .reachable(let names):
            installedModelNames = names
        case .unreachable:
            installedModelNames = []
        }
    }

    private func saveSearxngBaseURL() {
        guard let url = URL(string: searxngBaseURLText) else { return }
        webSearchSettings.setSearxngBaseURL(url)
    }

    private func saveOllamaBaseURL() {
        guard let url = URL(string: ollamaBaseURLText) else { return }
        ollamaServerSettings.setBaseURL(url)
        onSettingsChanged()
        Task {
            await refreshInstalledModelNames()
        }
    }

    /// Clears any already-cached kanji data so the new source is actually
    /// used — `KyoikuKanjiFetcher.fetchAndCacheIfNeeded()` is a no-op once
    /// something is cached, so switching sources would otherwise silently
    /// keep showing the old source's data until the cache expired on its
    /// own (which it never does).
    private func saveKanjiSourceURL() {
        guard let url = URL(string: kanjiSourceURLText) else { return }
        kanjiSourceSettings.setPrimaryURL(url)
        KyoikuKanjiCache().clear()
        onSettingsChanged()
    }
}
