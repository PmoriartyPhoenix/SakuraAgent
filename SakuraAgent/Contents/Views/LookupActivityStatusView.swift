import SwiftUI

/// A single muted line showing what kind of lookup is happening right now —
/// a web search, or something local such as Python math or the dictionary.
/// Renders nothing while idle.
struct LookupActivityStatusView: View {
    let searchStatusReporter: SearchActivityStatusReporter
    let ensembleStatusReporter: EnsembleStatusReporter
    let isDictionaryLookupRunning: Bool

    var body: some View {
        if let description = LookupActivityDescriber.describe(
            search: searchStatusReporter.phase,
            ensemble: ensembleStatusReporter.phase,
            isDictionaryLookupRunning: isDictionaryLookupRunning
        ) {
            Label(description.text, systemImage: description.kind == .web ? "globe" : "desktopcomputer")
                .font(.caption)
                .italic()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .accessibilityLabel(description.text)
        }
    }
}
