import SwiftUI
import UniformTypeIdentifiers

/// The chat window's inspector panel: a keyword graph tab (plus a button to
/// open the separate Search Results window) and a Folders tab for scoping
/// `search_documents` to this window only (never persisted).
struct VisualSearchInspectorView: View {
    let store: VisualSearchStore
    let documentSearchScope: DocumentSearchScope
    let onFoldersChanged: () -> Void

    private enum Tab: String, CaseIterable, Identifiable {
        case graph, folders
        var id: String { rawValue }
        var title: String {
            switch self {
            case .graph: String(localized: "Graph")
            case .folders: String(localized: "Folders")
            }
        }
    }

    @State private var selectedTab: Tab = .graph
    @State private var isShowingFolderImporter = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top])

            switch selectedTab {
            case .graph:
                graphTab
            case .folders:
                foldersTab
            }
        }
        .fileImporter(isPresented: $isShowingFolderImporter, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            documentSearchScope.addFolders(urls)
            onFoldersChanged()
        }
    }

    private var graphTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if store.graph.nodes.isEmpty {
                    ContentUnavailableView(
                        String(localized: "No Search Graph Yet"),
                        systemImage: "point.3.connected.trianglepath.dotted",
                        description: Text("Ask something that triggers a web or document search.")
                    )
                    .padding(.top, 40)
                } else {
                    Text(store.originalQuery)
                        .font(.headline)
                        .padding(.horizontal)
                    KeywordGraphView(store: store)
                        .padding(.horizontal)
                    Button {
                        openWindow(id: "search-results")
                    } label: {
                        Label(String(localized: "Open Results Window"), systemImage: "list.bullet.rectangle")
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
    }

    private var foldersTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Document Search Folders")
                    .font(.headline)
                Spacer()
                Button {
                    isShowingFolderImporter = true
                } label: {
                    Label(String(localized: "Add"), systemImage: "plus")
                }
                .accessibilityLabel(String(localized: "Add document search folder"))
            }
            .padding([.horizontal, .top])

            if documentSearchScope.preparingLargeFileCount > 0 {
                Label("Preparing \(documentSearchScope.preparingLargeFileCount) large file(s)…", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }

            if documentSearchScope.folders.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Folders"),
                    systemImage: "folder.badge.plus",
                    description: Text("Add a folder to let the assistant search your documents.")
                )
            } else {
                List {
                    ForEach(documentSearchScope.folders, id: \.self) { folder in
                        Text(folder.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            documentSearchScope.removeFolder(documentSearchScope.folders[index])
                        }
                        onFoldersChanged()
                    }
                }
                .listStyle(.plain)
            }

            Text("Only for this window. Not saved.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.bottom)
        }
    }
}
