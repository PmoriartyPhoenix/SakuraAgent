import SwiftUI
import UniformTypeIdentifiers

/// The chat window's slide-out: exactly one `SupportPanel` at a time, with a
/// header to detach it into its own window or close it.
struct VisualSearchInspectorView: View {
    let store: VisualSearchStore
    let panel: SupportPanel
    let documentSearchScope: DocumentSearchScope
    let progressController: WebsitePlanProgressController
    let onStartGuideStep: (WebsitePlanStep) -> Void
    let onFinishGuideStep: (WebsitePlanStep) -> Void
    let onFoldersChanged: () -> Void
    let onDetach: (SupportPanel) -> Void
    let onClose: () -> Void

    @State private var isShowingFolderImporter = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch panel {
            case .folders:
                foldersContent
            case .guide:
                GuideProgressPanelView(
                    progressController: progressController,
                    onStartStep: onStartGuideStep,
                    onFinishStep: onFinishGuideStep
                )
            default:
                SupportPanelContentView(panel: panel, store: store)
            }
        }
        .fileImporter(isPresented: $isShowingFolderImporter, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            documentSearchScope.addFolders(urls)
            onFoldersChanged()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(panel.title, systemImage: panel.systemImage).font(.headline)
            Spacer()
            if panel == .links || panel == .graph {
                Button {
                    openWindow(id: "search-results")
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                }
                .help(appString("Open the full results window"))
                .accessibilityLabel(appString("Open the full results window"))
            }
            if panel.canOpenAsWindow {
                Button { onDetach(panel) } label: { Image(systemName: "macwindow") }
                    .help(appString("Open in its own window"))
                    .accessibilityLabel(appString("Open in its own window"))
            }
            Button(action: onClose) { Image(systemName: "xmark") }
                .help(appString("Close panel"))
                .accessibilityLabel(appString("Close panel"))
        }
        .buttonStyle(.borderless)
        .padding(10)
    }

    private var foldersContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Document Search Folders")
                    .font(.headline)
                Spacer()
                Button {
                    isShowingFolderImporter = true
                } label: {
                    Label(appString("Add"), systemImage: "plus")
                }
                .help(appString("Add a folder to search with your documents"))
                .accessibilityLabel(appString("Add document search folder"))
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
                    appString("No Folders"),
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
