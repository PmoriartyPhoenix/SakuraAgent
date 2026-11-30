import SwiftUI

/// Hosts whatever `RichContentViewerController` currently holds — opened by
/// `MainChatWindowView` via `openWindow(id: "search-media")` when
/// `search_images` (or a future rich-content tool) presents something that
/// isn't plain chat text. A free-standing, user-resizable window rather than
/// a sheet, since image results benefit from being enlarged or kept open
/// alongside the chat.
struct RichContentViewerWindowView: View {
    let controller: RichContentViewerController

    var body: some View {
        content
            .frame(minWidth: 360, minHeight: 280)
    }

    @ViewBuilder
    private var content: some View {
        switch controller.currentItem?.payload {
        case .images(let query, let results):
            ImageResultsGridView(query: query, results: results)
        case nil:
            ContentUnavailableView(
                String(localized: "No results yet"),
                systemImage: "photo.on.rectangle"
            )
        }
    }
}

/// Grid of `search_images` results — thumbnail, title, and an "Open this
/// page" link (reusing `AllowedWebPageOpener`'s https-only, click-to-open
/// policy — never opened automatically).
private struct ImageResultsGridView: View {
    let query: String
    let results: [ImageSearchResult]

    @State private var safeBrowsingWarning: String?

    private let opener = AllowedWebPageOpener(allowedHostSuffixes: nil)
    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(results, id: \.imageURL) { result in
                    VStack(alignment: .leading, spacing: 4) {
                        AsyncImage(url: result.imageURL) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().aspectRatio(contentMode: .fit)
                            case .failure:
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            case .empty:
                                ProgressView()
                            @unknown default:
                                EmptyView()
                            }
                        }
                        .frame(height: 140)
                        .frame(maxWidth: .infinity)
                        .background(.quaternary.opacity(0.3))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        Text(result.title)
                            .font(.caption)
                            .lineLimit(2)

                        Button(result.pageURL.host ?? result.pageURL.absoluteString) {
                            Task { await open(result.pageURL) }
                        }
                        .help(String(localized: "Open this page in your browser"))
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                }
            }
            .padding()
        }
        .navigationTitle(String(localized: "Images: \(query)"))
        .alert(
            String(localized: "This page was blocked"),
            isPresented: Binding(get: { safeBrowsingWarning != nil }, set: { if !$0 { safeBrowsingWarning = nil } })
        ) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(safeBrowsingWarning ?? "")
        }
    }

    private func open(_ url: URL) async {
        switch await opener.openIfSafe(url) {
        case .opened, .blockedByAllowlist:
            break
        case .blockedBySafeBrowsing(let threatTypes):
            let threatList = threatTypes.joined(separator: ", ")
            safeBrowsingWarning = String(localized: "Google Safe Browsing flagged this page (\(threatList)), so it wasn't opened.")
        }
    }
}
