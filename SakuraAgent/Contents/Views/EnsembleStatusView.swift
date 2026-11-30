import SwiftUI

/// Renders `EnsembleStatusReporter`'s current phase — italic, muted, with a
/// throbbing indicator while Ensemble is actively checking, same
/// light-colored/VoiceOver-friendly styling as `SearchActivityStatusView`.
/// When `isThinkingVisible` is off, active phases show a bare throbbing
/// dot with no status text; the confirmed/disputed outcome always shows
/// regardless, since that's a result, not step-by-step commentary.
struct EnsembleStatusView: View {
    let phase: EnsembleStatusPhase
    let isThinkingVisible: Bool

    @State private var isThrobbing = false

    var body: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .thinking:
            activeLine(appString("Ensemble: thinking..."))
        case .checkingMath:
            activeLine(appString("Ensemble: checking math with Python..."))
        case .searchingWeb(let query):
            activeLine(appString("Ensemble: checking the web for: \(query)"))
        case .verifyingWithSecondModel:
            activeLine(appString("Ensemble: verifying with a second model..."))
        case .confirmed:
            confirmedLine
        case .disputed(let message):
            disputedCard(message)
        }
    }

    @ViewBuilder
    private func activeLine(_ text: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.secondary)
                .frame(width: 6, height: 6)
                .opacity(isThrobbing ? 1.0 : 0.3)
                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: isThrobbing)
                .onAppear { isThrobbing = true }
                .onDisappear { isThrobbing = false }
            if isThinkingVisible {
                Text(text)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(text)
            }
        }
    }

    private var confirmedLine: some View {
        Label(appString("Checked"), systemImage: "checkmark.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func disputedCard(_ message: String) -> some View {
        Label {
            Text(message)
                .font(.caption)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(.orange)
        .padding(8)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(appString("Ensemble correction: \(message)"))
    }
}
