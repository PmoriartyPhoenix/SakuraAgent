import SwiftUI
import AppKit

/// The separate "Search Results" window (plan: dedicated window, id
/// "search-results"): a sortable, filterable table of the active chat
/// window's web and document results, driven entirely by
/// `VisualSearchStore` so filtering here re-highlights the main window's
/// graph and clicking a graph node there re-filters this table.
struct SearchResultsWindowView: View {
    let store: VisualSearchStore

    @State private var tableSortOrder = [KeyPathComparator(\SearchResultItem.relevance, order: .reverse)]
    @State private var safeBrowsingWarning: String?
    // Extra data, so closed until the toolbar button is pressed.
    @State private var isShowingReferences = false

    private let opener = AllowedWebPageOpener(allowedHostSuffixes: nil)

    var body: some View {
        VStack(spacing: 0) {
            if !store.graph.nodes.isEmpty {
                keywordChipBar
                Divider()
            }
            HSplitView {
                content
                    .frame(minWidth: 380)
                if isShowingReferences, !store.items.isEmpty {
                    ReferencesPanelView(store: store)
                        .frame(minWidth: 180, idealWidth: 220, maxWidth: 320)
                }
            }
        }
        .searchable(text: Binding(get: { store.textFilter }, set: { store.textFilter = $0 }), prompt: Text("Filter results"))
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $isShowingReferences) {
                    Label(String(localized: "References"), systemImage: "list.number")
                }
                if !store.isolatedKeywordIDs.isEmpty || !store.textFilter.isEmpty || store.focusedKeywordID != nil {
                    Button(String(localized: "Clear Filters")) {
                        store.clearFilters()
                    }
                    .help(String(localized: "Remove all filters and show every result"))
                }
            }
        }
        .alert(
            String(localized: "This page was blocked"),
            isPresented: Binding(get: { safeBrowsingWarning != nil }, set: { if !$0 { safeBrowsingWarning = nil } })
        ) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(safeBrowsingWarning ?? "")
        }
        .frame(minWidth: 560, minHeight: 420)
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            ContentUnavailableView(
                String(localized: "No Results Yet"),
                systemImage: "list.bullet.rectangle",
                description: Text("Ask something that triggers a web or document search.")
            )
        } else if store.visibleItems.isEmpty {
            ContentUnavailableView.search(text: store.textFilter)
        } else {
            resultsTable
        }
    }

    private var resultsTable: some View {
        Table(store.visibleItems, sortOrder: $tableSortOrder) {
            TableColumn(String(localized: "Result"), value: \.title) { item in
                resultCell(for: item)
            }
            .width(min: 220, ideal: 320)

            TableColumn(String(localized: "Source"), value: \.sourceLabel) { item in
                Text(item.sourceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 160)

            TableColumn(String(localized: "Relevance"), value: \.relevance) { item in
                RelevanceGaugeView(relevance: item.relevance)
            }
            .width(100)

            TableColumn(String(localized: "Keywords")) { item in
                keywordTags(for: item)
            }
            .width(min: 120, ideal: 200)
        }
        .onChange(of: tableSortOrder) { _, newValue in
            guard let first = newValue.first else { return }
            switch first.keyPath {
            case \SearchResultItem.relevance: store.sortOrder = .relevance
            case \SearchResultItem.title: store.sortOrder = .title
            case \SearchResultItem.sourceLabel: store.sortOrder = .source
            default: break
            }
        }
        .contextMenu(forSelectionType: SearchResultItem.ID.self) { selectedIDs in
            if let id = selectedIDs.first, let item = store.items.first(where: { $0.id == id }), case .document(let fileURL) = item.kind {
                Button(String(localized: "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                }
                .help(String(localized: "Show this file in Finder"))
            }
        } primaryAction: { selectedIDs in
            guard let id = selectedIDs.first, let item = store.items.first(where: { $0.id == id }) else { return }
            Task { await open(item) }
        }
    }

    private func resultCell(for item: SearchResultItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            icon(for: item)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.body.bold())
                    .lineLimit(1)
                Text(item.snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    @ViewBuilder
    private func icon(for item: SearchResultItem) -> some View {
        switch item.kind {
        case .web(let url):
            AsyncImage(url: faviconURL(for: url)) { phase in
                switch phase {
                case .success(let image): image.resizable().aspectRatio(contentMode: .fit)
                default: Image(systemName: "globe").foregroundStyle(.secondary)
                }
            }
        case .document(let fileURL):
            Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
        case .agent:
            Image(systemName: "sparkles").foregroundStyle(.secondary)
        }
    }

    private func faviconURL(for url: URL) -> URL? {
        guard let host = url.host else { return nil }
        return URL(string: "https://\(host)/favicon.ico")
    }

    private func keywordTags(for item: SearchResultItem) -> some View {
        let labels = item.keywordIDs.compactMap { id in store.graph.nodes.first { $0.id == id }?.label }
        return HStack(spacing: 4) {
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .font(.caption2)
                    .fontWeight(item.keywordIDs.contains(where: { $0 == store.focusedKeywordID }) ? .semibold : .regular)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var keywordChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.graph.nodes) { node in
                    Toggle(node.label, isOn: Binding(
                        get: { store.isolatedKeywordIDs.contains(node.id) },
                        set: { _ in store.toggleIsolation(node.id) }
                    ))
                    .toggleStyle(.button)
                    .controlSize(.small)
                }
            }
            .padding(8)
        }
    }

    private func open(_ item: SearchResultItem) async {
        switch item.kind {
        case .web(let url):
            switch await opener.openIfSafe(url) {
            case .opened, .blockedByAllowlist:
                break
            case .blockedBySafeBrowsing(let threatTypes):
                let threatList = threatTypes.joined(separator: ", ")
                safeBrowsingWarning = String(localized: "Google Safe Browsing flagged this page (\(threatList)), so it wasn't opened.")
            }
        case .document(let fileURL):
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
            NSWorkspace.shared.open(fileURL)
        case .agent:
            break
        }
    }
}
