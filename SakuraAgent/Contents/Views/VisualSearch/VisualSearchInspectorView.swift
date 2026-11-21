import SwiftUI
import UniformTypeIdentifiers

/// The chat window's slide-out panel: a Support tab (references, math steps
/// and links — see `SupportingDocumentationView`) and a Folders tab for scoping
/// `search_documents` to this window only (never persisted).
struct VisualSearchInspectorView: View {
    let store: VisualSearchStore
    let documentSearchScope: DocumentSearchScope
    let onFoldersChanged: () -> Void

    private enum Tab: String, CaseIterable, Identifiable {
        case support, folders
        var id: String { rawValue }
        var title: String {
            switch self {
            case .support: String(localized: "Support")
            case .folders: String(localized: "Folders")
            }
        }
    }

    @State private var selectedTab: Tab = .support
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
            case .support:
                supportTab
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

    private var supportTab: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    openWindow(id: "supporting-docs")
                } label: {
                    Label(String(localized: "Open in Window"), systemImage: "macwindow")
                }
                .controlSize(.small)
            }
            .padding(.horizontal)
            .padding(.top, 6)
            SupportingDocumentationView(store: store)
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
