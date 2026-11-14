import SwiftUI

/// Shown above the input box while the Ensemble panel is working, before
/// the main model starts answering: a pulsing "Thinking…" line plus one
/// muted line per agent as it finishes.
struct EnsembleThinkingView: View {
    let reporter: EnsembleStatusReporter

    var body: some View {
        if reporter.isPanelRunning {
            VStack(alignment: .leading, spacing: 2) {
                Label(String(localized: "Thinking…"), systemImage: "brain")
                    .symbolEffect(.pulse, options: .repeating)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
                ForEach(reporter.panelNotes) { note in
                    HStack(spacing: 4) {
                        if note.isCloud { CloudServiceBadge(service: note.service) }
                        Text("\(note.title): \(Self.preview(note.text))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(String(localized: "Thinking"))
        }
    }

    /// First line only, so a long agent answer doesn't fill the strip.
    static func preview(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
    }
}
