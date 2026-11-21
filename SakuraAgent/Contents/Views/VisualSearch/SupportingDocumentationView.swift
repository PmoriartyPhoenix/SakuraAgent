import SwiftUI

/// The extra data behind an answer, kept out of the chat: the references
/// ranked by prevalence, how a deterministic answer was worked out (the math
/// proof), and the list of links. Shown in the chat window's slide-out
/// panel and, detached, in its own window. Never open by default.
struct SupportingDocumentationView: View {
    let store: VisualSearchStore

    @State private var safeBrowsingWarning: String?
    private let opener = AllowedWebPageOpener(allowedHostSuffixes: nil)

    var body: some View {
        let references = store.rankedReferences
        let maximumPrevalence = max(references.map(\.prevalence).max() ?? 0, 0.0001)
        let proofs = store.supportingNotes.filter { $0.detail != nil }
        let links = store.linkList

        List {
            if references.isEmpty, proofs.isEmpty, links.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Supporting Documentation Yet"),
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("References, math steps and links appear here after an answer.")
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
                        .buttonStyle(.plain)
                    }
                }
            }
            if !proofs.isEmpty {
                Section(String(localized: "How it was worked out")) {
                    ForEach(proofs) { note in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.title).font(.subheadline.bold())
                            Text(note.detail ?? "").font(.callout).textSelection(.enabled)
                        }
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

/// The detached supporting-documentation window ("supporting-docs").
struct SupportingDocumentationWindowView: View {
    let store: VisualSearchStore

    var body: some View {
        SupportingDocumentationView(store: store)
            .frame(minWidth: 360, minHeight: 360)
    }
}

/// The detached keyword-graph window ("keyword-graph"): the prevalence web,
/// with nodes sized by how prevalent each keyword is.
struct KeywordGraphWindowView: View {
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
        .frame(minWidth: 420, minHeight: 360)
    }
}
