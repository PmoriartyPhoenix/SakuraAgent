import SwiftUI

/// Shown in the conversation, under the message being answered, while the Ensemble panel is working, before
/// the main model starts answering: a pulsing "Thinking…" line plus one
/// muted line per agent as it finishes. Shows five lines at a time and
/// scrolls to the newest; "Show all" opens every note in full.
struct EnsembleThinkingView: View {
    let reporter: EnsembleStatusReporter

    @State private var isExpanded = false

    /// Five `.caption2` lines plus the 2pt spacing between them.
    private static let collapsedHeight: CGFloat = 74
    private static let expandedMaxHeight: CGFloat = 320

    var body: some View {
        if reporter.isPanelRunning {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Label(String(localized: "Thinking…"), systemImage: "brain")
                        .symbolEffect(.pulse, options: .repeating)
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(isExpanded ? String(localized: "Show less") : String(localized: "Show all")) {
                        isExpanded.toggle()
                    }
                    .help(isExpanded ? String(localized: "Show fewer lines of each agent's answer") : String(localized: "Show each agent's full answer"))
                    .buttonStyle(.link)
                    .font(.caption2)
                }
                notesList
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: "Thinking"))
        }
    }

    private var notesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(reporter.panelNotes) { note in
                        HStack(alignment: .top, spacing: 4) {
                            if note.isCloud { CloudServiceBadge(service: note.service) }
                            Text("\(note.title): \(isExpanded ? (note.displayText ?? note.text) : Self.preview(note.displayText ?? note.text))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(isExpanded ? nil : 1)
                                .truncationMode(.tail)
                                .textSelection(.enabled)
                        }
                        .id(note.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: isExpanded ? Self.expandedMaxHeight : Self.collapsedHeight)
            // Collapsed view follows the newest note as agents finish.
            .onChange(of: reporter.panelNotes.count) {
                guard !isExpanded, let last = reporter.panelNotes.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// First line only, so a long agent answer doesn't fill the strip.
    static func preview(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
    }
}
