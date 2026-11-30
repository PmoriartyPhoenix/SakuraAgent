import SwiftUI

/// The hover (or pinned) guidance card: what to do in plain language, an
/// optional "Open this page" button (allowlisted — wiring the actual URL
/// needs a live chat session, Phase 8), an optional "Look this up" web
/// search button (Phase 6; `nil` until then, so no dead button renders),
/// and 1 to 3 suggested prompts (plan: "a card showing what to do in plain
/// language... and 1 to 3 suggested prompts").
///
/// Respects Reduce Transparency (plan: "respect Reduce Motion and Reduce
/// Transparency") by swapping the material background for an opaque one.
struct ChecklistItemHoverGuidanceView: View {
    let guidance: ChecklistItemGuidance
    let onOpenPage: (() -> Void)?
    let onLookThisUp: (() -> Void)?
    let onSuggestedPrompt: (String) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(guidance.helpText)
                .font(.callout)

            if let onOpenPage {
                Button(String(localized: "Open this page"), action: onOpenPage)
                .help(String(localized: "Open the page this step refers to"))
            }
            if let onLookThisUp {
                Button(String(localized: "Look this up"), action: onLookThisUp)
            }

            if !guidance.suggestedPrompts.isEmpty {
                HStack {
                    ForEach(guidance.suggestedPrompts, id: \.self) { prompt in
                        Button(prompt) { onSuggestedPrompt(prompt) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(10)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}
