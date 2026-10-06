import SwiftUI

/// Renders `SearchActivityStatusReporter`'s current phase as a light-colored,
/// muted line (plan: "a light-colored, muted 'thinking' line... readable in
/// both light and dark mode... announced to VoiceOver"). Not yet hosted
/// anywhere — Phase 8 decides where this "thin strip above the input
/// field" actually sits, per the plan's own fallback once a chat view
/// exists (see `Docs/Decisions/Package-Choices.md`).
struct SearchActivityStatusView: View {
    let phase: SearchActivityStatusPhase

    var body: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .searching(let query):
            statusLine(String(localized: "Searching the web for: \(query)"))
        case .readingResults(let siteNames):
            statusLine(String(localized: "Reading results from \(siteNames.joined(separator: ", "))"))
        case .writingAnswer:
            statusLine(String(localized: "Writing the answer"))
        case .collapsed(let sources):
            collapsedLine(sources)
        }
    }

    private func statusLine(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .italic()
            .foregroundStyle(.secondary)
            .accessibilityLabel(text)
    }

    private func collapsedLine(_ sources: [SearchResult]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Searched the web"))
                .font(.caption)
                .italic()
                .foregroundStyle(.secondary)
            ForEach(sources, id: \.url) { source in
                Link(source.title, destination: source.url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
