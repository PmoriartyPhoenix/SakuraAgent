import SwiftUI

/// One section of `SakuraAgentSettingsView`, switched between via a
/// segmented control rather than `TabView` — `TabView` turned out not to
/// lay out its tab bar correctly when hosted in this sheet (tabs rendered
/// stacked on top of each other instead of side by side), so this picks a
/// section explicitly and shows only that section's content.
private enum SettingsSection: CaseIterable, Identifiable {
    case language
    case modes
    case webSearch
    case japaneseOutput
    case ensemble
    case connectors
    case ollamaServer
    case generation
    case chatTriggers
    case dictionaries
    case runtimes
    #if !NO_MUSIC
    case music
    #endif
    case startupStatus
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .language: return appString("Language")
        case .modes: return appString("Modes")
        case .webSearch: return appString("Web Search")
        case .japaneseOutput: return appString("Japanese Output")
        case .ensemble: return appString("Ensemble")
        case .connectors: return appString("Connectors")
        case .ollamaServer: return appString("Ollama Server")
        case .generation: return appString("Generation")
        case .chatTriggers: return appString("Chat Triggers")
        case .dictionaries: return appString("Dictionaries")
        case .runtimes: return appString("Runtimes")
        #if !NO_MUSIC
        case .music: return appString("Music")
        #endif
        case .startupStatus: return appString("Startup Status")
        case .about: return appString("About")
        }
    }

    /// Segments show icons only, not `title` — five full-text labels (plus
    /// Japanese's own longer equivalents) don't reliably fit a segmented
    /// control's width, which is how the control ended up overflowing the
    /// window. `title` is still shown as a heading above the section's
    /// content, and doubles as each segment's accessibility label.
    var icon: String {
        switch self {
        case .language: return "globe"
        case .modes: return "square.stack.3d.up"
        case .webSearch: return "magnifyingglass"
        case .japaneseOutput: return "character.book.closed"
        case .ensemble: return "checkmark.seal"
        case .connectors: return "cloud"
        case .ollamaServer: return "server.rack"
        case .generation: return "slider.horizontal.3"
        case .chatTriggers: return "bolt.badge.a"
        case .dictionaries: return "books.vertical"
        case .runtimes: return "shippingbox"
        #if !NO_MUSIC
        case .music: return "music.note"
        #endif
        case .startupStatus: return "checklist"
        case .about: return "info.circle"
        }
    }
}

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
    let systemPromptPreview: String
    /// Threaded down to the Modes section (its own safety checks, and
    /// the browsing-level fallback slider) and used directly below for
    /// this view's own global "System prompt addition" gate, so every
    /// safety check in Settings reads the same content context.
    let declaredAgeRangeProvider: DeclaredAgeRangeProvider
    /// Threaded down to the new "Startup Status" section, which shows the
    /// same checklist the splash screen does and can restart the private
    /// search engine.
    let startupCoordinator: StartupCoordinator
    let searxngService: SearxngServiceController
    /// Shown as the Ollama "Running" row in the Startup Status section.
    let connectionMonitor: OllamaConnectionMonitor
    /// Drives the Language section (the first one shown).
    let languageController: LanguagePreferenceController
    var onSettingsChanged: () -> Void = {}

    @State private var isWebsiteHelperSearchEnabled: Bool
    @State private var isGeneralHelperSearchEnabled: Bool
    @State private var isHomeworkHelperSearchEnabled: Bool
    @State private var selectedEngines: Set<String>
    @State private var hintedCategories: Set<String>
    @State private var blockedCategories: Set<String>
    @State private var isJapanSearchEnabled: Bool
    @State private var isShowingSearchEnginesPopover = false
    @State private var safeBrowsingAPIKeyText: String
    @State private var gradeLevelSetting: GradeLevelSetting
    @State private var ollamaBaseURLText: String
    @State private var ollamaServerMode: OllamaServerMode
    @State private var kanjiSourceURLText: String
    @State private var installedModelNames: [String] = []
    @State private var isCheckingModels = false
    @State private var isEnsembleEnabled: Bool
    @State private var isEnsembleThinkingVisible: Bool
    @State private var ensemblePanelModelCount: Int
    @State private var temperature: Double
    @State private var customSystemPromptAddition: String
    @State private var isReadAloudEnabled: Bool
    @State private var selectedSection: SettingsSection = .language
    @State private var isCheckingCustomAddition = false
    @State private var customAdditionRejectionReason: String?

    @Environment(\.dismiss) private var dismiss

    private let ollamaServerSettings = OllamaServerSettingsStore()
    private let kanjiSourceSettings = KyoikuKanjiSourceSettingsStore()
    private let ensembleSettings = EnsembleSettingsStore()
    private let chatGenerationSettings = ChatGenerationSettingsStore()
    private let readAloudSettings = ReadAloudSettingsStore()
    private let safeBrowsingAPIKeyStore = SafeBrowsingAPIKeyStore()
    private let safetyChecker = PromptSafetyChecker()

    init(
        webSearchSettings: WebSearchSettingsStore,
        updateCheckCoordinator: UpdateCheckCoordinator,
        kanjiGradeLevelStore: KanjiGradeLevelStore,
        systemPromptPreview: String = "",
        declaredAgeRangeProvider: DeclaredAgeRangeProvider,
        startupCoordinator: StartupCoordinator,
        searxngService: SearxngServiceController,
        connectionMonitor: OllamaConnectionMonitor,
        languageController: LanguagePreferenceController,
        onSettingsChanged: @escaping () -> Void = {}
    ) {
        self.webSearchSettings = webSearchSettings
        self.languageController = languageController
        self.updateCheckCoordinator = updateCheckCoordinator
        self.kanjiGradeLevelStore = kanjiGradeLevelStore
        self.systemPromptPreview = systemPromptPreview
        self.declaredAgeRangeProvider = declaredAgeRangeProvider
        self.startupCoordinator = startupCoordinator
        self.searxngService = searxngService
        self.connectionMonitor = connectionMonitor
        self.onSettingsChanged = onSettingsChanged
        _isWebsiteHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .websiteHelper))
        _isGeneralHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .generalHelper))
        _isHomeworkHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .homeworkHelper))
        _selectedEngines = State(initialValue: webSearchSettings.selectedEngines)
        _hintedCategories = State(initialValue: webSearchSettings.hintedCategories)
        _blockedCategories = State(initialValue: webSearchSettings.blockedCategories)
        _isJapanSearchEnabled = State(initialValue: webSearchSettings.isJapanSearchEnabled)
        _safeBrowsingAPIKeyText = State(initialValue: SafeBrowsingAPIKeyStore().apiKey ?? "")
        _gradeLevelSetting = State(initialValue: kanjiGradeLevelStore.setting)
        _ollamaBaseURLText = State(initialValue: OllamaServerSettingsStore().externalBaseURL.absoluteString)
        _ollamaServerMode = State(initialValue: OllamaServerSettingsStore().mode)
        _kanjiSourceURLText = State(initialValue: KyoikuKanjiSourceSettingsStore().primaryURL.absoluteString)
        _isEnsembleEnabled = State(initialValue: EnsembleSettingsStore().isEnabled)
        _isEnsembleThinkingVisible = State(initialValue: EnsembleSettingsStore().isThinkingVisible)
        _ensemblePanelModelCount = State(initialValue: EnsembleSettingsStore().panelModelCount)
        _temperature = State(initialValue: ChatGenerationSettingsStore().temperature)
        _customSystemPromptAddition = State(initialValue: ChatGenerationSettingsStore().customSystemPromptAddition)
        _isReadAloudEnabled = State(initialValue: ReadAloudSettingsStore().isEnabled)
    }

    /// A segmented nav control picks one section at a time (rather than one
    /// long scrolling `Form`, or `TabView`'s unreliable-in-a-sheet tab bar —
    /// see `SettingsSection`'s doc comment) so the window only ever needs to
    /// fit whichever section is currently selected. The content area is
    /// also wrapped in a `ScrollView` as a belt-and-suspenders fallback in
    /// case a section (most likely "Ollama Server", with a variable-length
    /// model list) still grows taller than the window on some machine.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("", selection: $selectedSection) {
                ForEach(SettingsSection.allCases) { section in
                    Image(systemName: section.icon)
                        .accessibilityLabel(section.title)
                        .help(section.title)
                        .tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .padding([.horizontal, .top])
            .overlay(alignment: .topTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .help(appString("Close settings"))
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(appString("Close"))
                .padding(.trailing, 12)
                .padding(.top, 8)
            }

            Text(selectedSection.title)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 8)
                .padding(.horizontal)

            ScrollView {
                sectionContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical)
            }
        }
        .frame(minWidth: 560, minHeight: 420)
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
        .onChange(of: gradeLevelSetting) { _, newValue in
            kanjiGradeLevelStore.setting = newValue
            onSettingsChanged()
        }
        .onChange(of: isEnsembleEnabled) { _, newValue in
            ensembleSettings.setIsEnabled(newValue)
            onSettingsChanged()
        }
        .onChange(of: installedModelNames) { _, _ in clampEnsemblePanelModelCount() }
        .onChange(of: ensemblePanelModelCount) { _, newValue in
            ensembleSettings.setPanelModelCount(newValue)
            onSettingsChanged()
        }
        .onChange(of: isEnsembleThinkingVisible) { _, newValue in
            ensembleSettings.setIsThinkingVisible(newValue)
            onSettingsChanged()
        }
        .onChange(of: temperature) { _, newValue in
            chatGenerationSettings.setTemperature(newValue)
            onSettingsChanged()
        }
        .onChange(of: isReadAloudEnabled) { _, newValue in
            readAloudSettings.setIsEnabled(newValue)
            onSettingsChanged()
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .language: LanguageSettingsSectionView(controller: languageController)
        case .modes: ModeSettingsSectionView(declaredAgeRangeProvider: declaredAgeRangeProvider)
        case .webSearch: webSearchForm
        case .japaneseOutput: japaneseOutputForm
        case .ensemble: ensembleForm
        case .connectors: CloudConnectorsSettingsSectionView()
        case .ollamaServer: ollamaServerForm
        case .generation: generationForm
        case .chatTriggers: ChatTriggerSettingsSectionView()
        case .dictionaries: DictionarySettingsSectionView()
        case .runtimes: RuntimesSettingsSectionView()
        #if !NO_MUSIC
        case .music: MusicSettingsSectionView()
        #endif
        case .startupStatus: StartupStatusSectionView(startupCoordinator: startupCoordinator, searxngService: searxngService, connectionMonitor: connectionMonitor)
        case .about: AboutSectionView()
        }
    }

    /// Left margin shared by every section's content — plain `VStack`s
    /// rather than `Form`, since `Form` on macOS centers its own grid as a
    /// block when given more width than it needs, which left the toggles
    /// looking centered even inside a leading-aligned parent.
    private static let sectionMargin: CGFloat = 24

    private func categoryChecklist(selection: Binding<Set<String>>, onChange: @escaping (Set<String>) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(SearchCategoryCatalog.categories) { category in
                Toggle(category.displayName, isOn: Binding(
                    get: { selection.wrappedValue.contains(category.id) },
                    set: { isOn in
                        if isOn {
                            selection.wrappedValue.insert(category.id)
                        } else {
                            selection.wrappedValue.remove(category.id)
                        }
                        onChange(selection.wrappedValue)
                    }
                ))
            }
        }
    }

    private var webSearchForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(appString("Checked: that mode can search the web when it doesn't already know the answer, and will show its sources. Unchecked: it only answers from what it already knows."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(AssistantMode.websiteHelper.displayName, isOn: $isWebsiteHelperSearchEnabled)
                .help(appString("When checked, Website Helper can search the web for things it doesn't already know and show its sources."))
            Toggle(AssistantMode.generalHelper.displayName, isOn: $isGeneralHelperSearchEnabled)
                .help(appString("When checked, General Helper can search the web for things it doesn't already know and show its sources."))
            Toggle(AssistantMode.homeworkHelper.displayName, isOn: $isHomeworkHelperSearchEnabled)
                .help(appString("When checked, Homework Helper can search the web for things it doesn't already know and show its sources. It never uses search to find or check an answer."))
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Search engine"))
                Text(appString("Searches run through a private SearXNG instance this app runs for itself — nothing else on this Mac can reach it. See Startup Status for whether it's running."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    selectedSection = .startupStatus
                } label: {
                    Label(appString("Open Startup Status"), systemImage: "checklist")
                }
                .help(appString("Show the startup checks and install status"))
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Search engines to combine"))
                Text(appString("Choose which of your SearXNG instance's engines to combine results from. Leave none checked to use the instance's own defaults, or whichever category applies. Takes effect the next time a chat window starts."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    isShowingSearchEnginesPopover = true
                } label: {
                    Label(appString("Search Engines List"), systemImage: "list.bullet")
                }
                .help(appString("Show which search engines are available"))
                .popover(isPresented: $isShowingSearchEnginesPopover) {
                    SearchEnginesPopoverView(webSearchSettings: webSearchSettings, selectedEngines: $selectedEngines)
                }
                if !selectedEngines.isEmpty {
                    Text(selectedEngines.sorted().joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Preferred categories (hint)"))
                Text(appString("The default category used when the assistant's search doesn't specify one itself. Not a hard restriction — the assistant may still choose a different, unblocked category when it fits the question better."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                categoryChecklist(selection: $hintedCategories, onChange: webSearchSettings.setHintedCategories)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Blocked categories"))
                Text(appString("Never searched, even if the assistant asks for one of these or it's also checked above as preferred."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                categoryChecklist(selection: $blockedCategories, onChange: webSearchSettings.setBlockedCategories)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle(appString("Allow Japan Search (jpsearch.go.jp)"), isOn: $isJapanSearchEnabled)
                    .onChange(of: isJapanSearchEnabled) { _, newValue in
                        webSearchSettings.setJapanSearchEnabled(newValue)
                    }
                Text(appString("A national digital database of Japan's historical and cultural assets (library, museum, and archive records). Not a general web engine, so it only runs for the categories above that best match its own content — Images, Videos, Music, Files, or Map — whether checked as preferred or chosen by the assistant itself."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Google Safe Browsing API key"))
                Text(appString("When set, every page this app opens on its own — a link the assistant navigates to, or an \"Open this page\" result — is checked against Google Safe Browsing first. Stored in the Keychain, not with your other settings. Leave blank to skip this check."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField(appString("API key"), text: $safeBrowsingAPIKeyText)
                    .labelsHidden()
                    .onSubmit(saveSafeBrowsingAPIKey)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.horizontal, Self.sectionMargin)
    }

    private var japaneseOutputForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(appString("Grade level"), selection: $gradeLevelSetting) {
                ForEach(GradeLevelSetting.allCases, id: \.self) { level in
                    Text(level.displayName).tag(level)
                }
            }
            Text(MathLevelGuide.settingsCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(appString("Kanji list source"), text: $kanjiSourceURLText)
                .onSubmit(saveKanjiSourceURL)
                .textFieldStyle(.roundedBorder)
            LabeledContent(appString("Fallback source")) {
                Text("kanjiapi.dev")
            }
            .foregroundStyle(.secondary)
            .disabled(true)
        }
        .padding(.horizontal, Self.sectionMargin)
    }

    /// The agents that can fill panel slots right now: models other than the answering one,
    /// ready cloud models, and the web agent when search is on for any mode.
    private var maximumEnsemblePanelAgentCount: Int {
        EnsembleSettingsStore.maximumPanelAgentCount(
            localModelCount: installedModelNames.count,
            cloudModelCount: ConnectorAvailability().enabledReadyCloudServices().count,
            isWebSearchAvailable: AssistantMode.allCases.contains { webSearchSettings.isEnabled(for: $0) }
        )
    }

    /// The stepper's range: normally 3 or more, but never above what's available.
    private var ensemblePanelAgentRange: ClosedRange<Int> {
        let upper = max(maximumEnsemblePanelAgentCount, 1)
        return min(EnsembleSettingsStore.minimumPanelAgentCount, upper)...upper
    }

    /// Pulls a saved count back down when fewer agents are available than it asks for.
    private func clampEnsemblePanelModelCount() {
        let limit = ensemblePanelAgentRange.upperBound
        if ensemblePanelModelCount > limit { ensemblePanelModelCount = limit }
    }

    private var ensembleForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(appString("Double-check answers with a second model"), isOn: $isEnsembleEnabled)
            Toggle(appString("Show what Ensemble is checking"), isOn: $isEnsembleThinkingVisible)
            Stepper(value: $ensemblePanelModelCount, in: ensemblePanelAgentRange) {
                Text(appString("Agents on the panel: \(ensemblePanelModelCount)"))
            }
            .help(appString("How many agents answer each question before the final reply. The maximum is the models that can answer (other than the main one), cloud models, and the web agent when search is on. Math, dictionary and translation agents answer on their own and take no slot. More agents is slower. Math solved by Python skips the panel."))
            MathToolsRow()
            Divider()
            EnsembleKeywordsSettingsView()
        }
        .padding(.horizontal, Self.sectionMargin)
    }

    private var ollamaServerForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(appString("Ollama server"), selection: $ollamaServerMode) {
                Text(appString("Built-in (recommended)")).tag(OllamaServerMode.builtIn)
                Text(appString("My own Ollama server")).tag(OllamaServerMode.external)
            }
            .pickerStyle(.segmented)
            .onChange(of: ollamaServerMode) { _, newMode in
                ollamaServerSettings.setMode(newMode)
                onSettingsChanged()
            }
            if ollamaServerMode == .builtIn {
                Text(appString("SakuraAgent runs its own private Ollama, so nothing else needs to be installed. Models are stored in /Users/Shared/SakuraAgent so every user on this Mac shares them. Restart SakuraAgent after changing this."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                TextField(appString("Server address"), text: $ollamaBaseURLText)
                    .onSubmit(saveOllamaBaseURL)
                    .textFieldStyle(.roundedBorder)
                Text(appString("SakuraAgent only connects to this server; it doesn't start or update it. Restart SakuraAgent after changing this."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            availableModelsRow
            installModelMenu
            UpdateCheckConsoleView(coordinator: updateCheckCoordinator)
        }
        .padding(.horizontal, Self.sectionMargin)
    }

    private var generationForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(appString("Read responses aloud"), isOn: $isReadAloudEnabled)
                Text(appString("Speaks each reply using the system's Siri voice, in English or Japanese to match the reply."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LabeledContent(appString("Temperature")) {
                Slider(value: $temperature, in: 0...2, step: 0.1) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("0")
                } maximumValueLabel: {
                    Text("2")
                }
                Text(temperature.formatted(.number.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 32, alignment: .trailing)
            }
            if !systemPromptPreview.isEmpty {
                ScrollView {
                    Text(systemPromptPreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 60, maxHeight: 120)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                .accessibilityLabel("Built-in system prompt")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(appString("System prompt addition"))
                Text(appString("Added after each mode's own system prompt — mode guardrails (like Homework Helper never stating the final answer) still apply no matter what's typed here. Checked for safety before it's saved."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $customSystemPromptAddition)
                    .font(.body)
                    .frame(minHeight: 60, maxHeight: 120)
                    .overlay(alignment: .topLeading) {
                        if customSystemPromptAddition.isEmpty {
                            Text(appString("e.g. \"Always answer in a friendly, casual tone.\""))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                HStack {
                    if isCheckingCustomAddition {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(appString("Save")) { Task { await saveCustomSystemPromptAddition() } }
                        .help(appString("Save this custom system prompt addition"))
                    }
                    if let customAdditionRejectionReason {
                        Text(customAdditionRejectionReason)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .padding(.horizontal, Self.sectionMargin)
    }

    @ViewBuilder
    private var availableModelsRow: some View {
        if isCheckingModels {
            ProgressView(appString("Checking..."))
        } else if installedModelNames.isEmpty {
            Text(appString("No models found — check the server address."))
                .foregroundStyle(.secondary)
        } else {
            DisclosureGroup(appString("Available models (\(installedModelNames.count))")) {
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
            Menu(appString("Install a model")) {
                ForEach(notYetInstalled, id: \.self) { name in
                    Button(name) {
                        updateCheckCoordinator.installOptionalModel(name)
                    }
                }
            }
            .help(appString("Download an optional model"))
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

    private func saveSafeBrowsingAPIKey() {
        safeBrowsingAPIKeyStore.setAPIKey(safeBrowsingAPIKeyText)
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

    /// A hard gate, same as the Modes section's "Additional Rules" popup:
    /// this text is injected into every mode's system prompt, so it's
    /// only ever persisted after `PromptSafetyChecker` confirms it isn't
    /// a jailbreak/manipulation attempt and is appropriate for the
    /// configured age range. Empty text always clears without a check.
    private func saveCustomSystemPromptAddition() async {
        let trimmed = customSystemPromptAddition.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            chatGenerationSettings.setCustomSystemPromptAddition("")
            customAdditionRejectionReason = nil
            onSettingsChanged()
            return
        }
        isCheckingCustomAddition = true
        customAdditionRejectionReason = nil
        let verdict = await safetyChecker.check(text: trimmed, ageRangeDescription: declaredAgeRangeProvider.effectiveContentContext)
        isCheckingCustomAddition = false
        switch verdict {
        case .some(let verdict) where verdict.isSafe:
            chatGenerationSettings.setCustomSystemPromptAddition(trimmed)
            onSettingsChanged()
        case .some(let verdict):
            customAdditionRejectionReason = verdict.reason.isEmpty
                ? appString("This couldn't be saved — it didn't pass the safety check.")
                : verdict.reason
        case .none:
            customAdditionRejectionReason = appString("Couldn't verify this is safe right now. Check that Ollama is running or Apple Intelligence is available, then try again.")
        }
    }
}
