import SwiftUI

/// Settings sheet (plan: "Settings: web search on/off per mode, search
/// provider... and source links in chat" plus "a 'Check for Ollama and
/// model updates' action"). Source-link display lives in the chat
/// transcript itself (ManifoldKit renders tool-result citations inline);
/// there's no separate setting for it here.
struct SakuraAgentSettingsView: View {
    let webSearchSettings: WebSearchSettingsStore
    let updateCheckCoordinator: UpdateCheckCoordinator
    var onWebSearchSettingChanged: () -> Void = {}

    @State private var isWebsiteHelperSearchEnabled: Bool
    @State private var isGeneralHelperSearchEnabled: Bool
    @State private var isHomeworkHelperSearchEnabled: Bool
    @State private var searxngBaseURLText: String

    init(
        webSearchSettings: WebSearchSettingsStore,
        updateCheckCoordinator: UpdateCheckCoordinator,
        onWebSearchSettingChanged: @escaping () -> Void = {}
    ) {
        self.webSearchSettings = webSearchSettings
        self.updateCheckCoordinator = updateCheckCoordinator
        self.onWebSearchSettingChanged = onWebSearchSettingChanged
        _isWebsiteHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .websiteHelper))
        _isGeneralHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .generalHelper))
        _isHomeworkHelperSearchEnabled = State(initialValue: webSearchSettings.isEnabled(for: .homeworkHelper))
        _searxngBaseURLText = State(initialValue: webSearchSettings.searxngBaseURL.absoluteString)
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
            Section(String(localized: "Ollama")) {
                UpdateCheckConsoleView(coordinator: updateCheckCoordinator)
            }
        }
        .padding()
        .frame(minWidth: 360, minHeight: 320)
        .onChange(of: isWebsiteHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .websiteHelper)
            onWebSearchSettingChanged()
        }
        .onChange(of: isGeneralHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .generalHelper)
            onWebSearchSettingChanged()
        }
        .onChange(of: isHomeworkHelperSearchEnabled) { _, newValue in
            webSearchSettings.setEnabled(newValue, for: .homeworkHelper)
            onWebSearchSettingChanged()
        }
    }

    private func saveSearxngBaseURL() {
        guard let url = URL(string: searxngBaseURLText) else { return }
        webSearchSettings.setSearxngBaseURL(url)
    }
}
