import SwiftUI

/// Settings' "Search Engines List" button opens this: the real engine
/// list for the user's own SearXNG instance (fetched live via
/// `SearxngConfigClient`, since the engine set varies per instance),
/// browsable by category, with a checkbox per engine tied to
/// `WebSearchSettingsStore.selectedEngines`.
struct SearchEnginesPopoverView: View {
    let webSearchSettings: WebSearchSettingsStore
    @Binding var selectedEngines: Set<String>

    @State private var browseCategory = "general"
    @State private var fetchedConfig: SearxngConfigClient.Config?
    @State private var isLoading = false
    @State private var fetchErrorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search Engines")
                .font(.headline)

            Picker(String(localized: "Category"), selection: $browseCategory) {
                ForEach(availableCategories, id: \.self) { category in
                    Text(SearchCategoryCatalog.displayName(for: category)).tag(category)
                }
            }

            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let fetchErrorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(fetchErrorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(String(localized: "Retry")) {
                            Task { await fetchConfig() }
                        }
                        .help(String(localized: "Check the search engines again"))
                    }
                } else if enginesInCategory.isEmpty {
                    Text("No engines in this category on this instance.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    List(enginesInCategory, id: \.name) { engine in
                        Toggle(engine.name, isOn: Binding(
                            get: { selectedEngines.contains(engine.name) },
                            set: { isOn in
                                if isOn {
                                    selectedEngines.insert(engine.name)
                                } else {
                                    selectedEngines.remove(engine.name)
                                }
                                webSearchSettings.setSelectedEngines(selectedEngines)
                            }
                        ))
                    }
                    .listStyle(.plain)
                }
            }
            .frame(minHeight: 220)
        }
        .padding()
        .frame(minWidth: 280, idealWidth: 320)
        .task { await fetchConfig() }
    }

    private var availableCategories: [String] {
        guard let fetchedConfig else { return SearchCategoryCatalog.categories.map(\.id) }
        return fetchedConfig.categories.sorted()
    }

    private var enginesInCategory: [SearxngConfigClient.EngineInfo] {
        (fetchedConfig?.engines ?? []).filter { $0.enabled && $0.categories.contains(browseCategory) }
    }

    private func fetchConfig() async {
        isLoading = true
        fetchErrorMessage = nil
        do {
            let transport = UnixSocketHTTPTransport(socketPath: SearxngPaths().socketURL.path)
            fetchedConfig = try await SearxngConfigClient(transport: transport).fetchConfig()
        } catch {
            fetchErrorMessage = String(localized: "Couldn't load the engine list. Check Settings \u{2192} Startup Status to see if the search engine is running.")
        }
        isLoading = false
    }
}
