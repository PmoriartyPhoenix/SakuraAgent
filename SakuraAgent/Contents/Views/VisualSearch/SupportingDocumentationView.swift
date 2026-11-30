import SwiftUI

/// The links panel: the sources behind the answer ranked by prevalence, then
/// every web link. Shown in the chat window's slide-out or detached in its own
/// window — never open by default.
struct LinksPanelView: View {
    let store: VisualSearchStore

    @State private var safeBrowsingWarning: String?
    private let opener = AllowedWebPageOpener(allowedHostSuffixes: nil)

    var body: some View {
        let references = store.rankedReferences
        let maximumPrevalence = max(references.map(\.prevalence).max() ?? 0, 0.0001)
        let links = store.linkList

        List {
            if references.isEmpty, links.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Links Yet"),
                    systemImage: "link",
                    description: Text("Sources and links appear here after a search.")
                )
            }
            if !references.isEmpty {
                Section(String(localized: "References by prevalence")) {
                    ForEach(references) { reference in
                        Button { store.textFilter = reference.source } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(reference.source).lineLimit(1)
                                    Spacer()
                                    Text("\(reference.resultCount)").font(.caption).foregroundStyle(.secondary)
                                }
                                ProgressView(value: reference.prevalence / maximumPrevalence).controlSize(.small)
                            }
                        }
                        .help(String(localized: "Show only results from this source"))
                        .buttonStyle(.plain)
                    }
                }
            }
            if !links.isEmpty {
                Section(String(localized: "Links")) {
                    ForEach(links, id: \.url) { link in
                        Button {
                            Task { await open(link.url) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(link.title).lineLimit(1)
                                Text(link.url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .help(String(localized: "Open this link in your browser"))
                        .buttonStyle(.plain)
                    }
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
    }

    private func open(_ url: URL) async {
        if case .blockedBySafeBrowsing(let threatTypes) = await opener.openIfSafe(url) {
            safeBrowsingWarning = String(localized: "Google Safe Browsing flagged this page (\(threatTypes.joined(separator: ", "))), so it wasn't opened.")
        }
    }
}

/// The math panel: how the last deterministic answer was worked out — the
/// problem as understood, the method, and the intermediate steps.
struct MathPanelView: View {
    let store: VisualSearchStore

    var body: some View {
        ScrollView {
            if let note = store.latestWorkedOutNote {
                VStack(alignment: .leading, spacing: 8) {
                    if note.restatedProblem == nil {
                        Text(note.title).font(.headline)
                        Text(note.text).font(.title3.monospaced()).textSelection(.enabled)
                        Divider()
                        Text(note.detail ?? "").font(.callout.monospaced()).textSelection(.enabled)
                    } else {
                        // The chat explains the steps; each line appears as its explanation is reached.
                        Text(String(localized: "Equation")).font(.headline)
                        Text(note.restatedProblem ?? "").font(.title3.monospaced()).textSelection(.enabled)
                        Divider()
                        ForEach(Array(note.walkthroughSteps.prefix(store.revealedStepCount).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.callout.monospaced()).textSelection(.enabled)
                        }
                        if store.revealedStepCount < note.walkthroughSteps.count {
                            Text(String(localized: "The next step appears when the chat explains it."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            } else {
                ContentUnavailableView(
                    String(localized: "No Math Yet"),
                    systemImage: "function",
                    description: Text("Ask a math problem, then ask how it was done.")
                )
            }
        }
    }
}

/// The graph panel: the keyword web, with nodes sized by how prevalent each
/// keyword is.
struct KeywordGraphPanelView: View {
    let store: VisualSearchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.graph.nodes.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Search Graph Yet"),
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text("Ask something that triggers a search to see its keywords.")
                )
            } else {
                Text(store.originalQuery).font(.headline)
                KeywordGraphView(store: store)
            }
        }
        .padding()
    }
}

/// Chooses the content for one panel; the slide-out and the panel windows
/// both draw through this, so they never drift apart. `.folders` is the
/// slide-out's own view (it needs the window's `DocumentSearchScope`).
struct SupportPanelContentView: View {
    let panel: SupportPanel
    let store: VisualSearchStore

    var body: some View {
        switch panel {
        case .map: MapPanelView(store: store)
        case .links: LinksPanelView(store: store)
        case .graph: KeywordGraphPanelView(store: store)
        case .math: MathPanelView(store: store)
        case .folders: EmptyView()
        }
    }
}

/// A panel in its own window ("panel-<name>"). Opening one never touches the
/// chat window's slide-out.
struct SupportPanelWindowView: View {
    let panel: SupportPanel
    let store: VisualSearchStore

    var body: some View {
        SupportPanelContentView(panel: panel, store: store)
            .frame(minWidth: 380, minHeight: 360)
            .navigationTitle(panel.title)
    }
}
