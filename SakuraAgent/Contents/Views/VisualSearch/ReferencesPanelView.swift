import SwiftUI

/// Sources behind the current results, most prevalent first. Selecting one
/// filters the results table to that source. Shown in the chat window's
/// inspector and, optionally, beside the Search Results table — never open
/// by default.
struct ReferencesPanelView: View {
    let store: VisualSearchStore

    var body: some View {
        let references = store.rankedReferences
        let maximumPrevalence = max(references.map(\.prevalence).max() ?? 0, 0.0001)
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "References by prevalence"))
                .font(.headline)
                .padding(10)
            if references.isEmpty {
                ContentUnavailableView(
                    String(localized: "No References Yet"),
                    systemImage: "list.number",
                    description: Text("Ask something that triggers a web or document search.")
                )
            } else {
                List(references) { reference in
                    Button {
                        store.textFilter = reference.source
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                icon(for: reference.kind)
                                Text(reference.source).lineLimit(1)
                                Spacer()
                                Text("\(reference.resultCount)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: reference.prevalence / maximumPrevalence)
                                .controlSize(.small)
                        }
                    }
                    .help(String(localized: "Show only results from this source"))
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("\(reference.source), \(reference.resultCount) results"))
                }
            }
        }
    }

    @ViewBuilder
    private func icon(for kind: SearchResultKind) -> some View {
        switch kind {
        case .web: Image(systemName: "globe").foregroundStyle(.secondary)
        case .document: Image(systemName: "doc").foregroundStyle(.secondary)
        case .agent: Image(systemName: "sparkles").foregroundStyle(.secondary)
        }
    }
}
