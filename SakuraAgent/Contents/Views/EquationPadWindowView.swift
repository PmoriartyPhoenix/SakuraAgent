import SwiftUI

/// Opened by the EQ button (`MainChatWindowView`), the same sibling-`Window`
/// relationship `DictationWindowView` has to the mic button: a trackpad
/// drawing surface, a candidate bar for fixing a misrecognized symbol, a
/// typeset preview, and the scientific keypad fallback.
struct EquationPadWindowView: View {
    let coordinator: EquationInputCoordinator

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            TrackpadDrawingView(coordinator: coordinator)
                .frame(minWidth: 420, minHeight: 200)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))

            candidateBar

            HStack(alignment: .top, spacing: 16) {
                previewSection
                EquationKeypadView(coordinator: coordinator)
                    .frame(width: 230)
            }

            actionButtons
        }
        .padding()
        .frame(minWidth: 700, minHeight: 520)
        .onExitCommand { dismiss() }
        .onDisappear {
            coordinator.isPadOpen = false
        }
    }

    /// Reserves its row's height even when empty so the keypad and preview
    /// below don't jump up and down as symbols commit.
    @ViewBuilder
    private var candidateBar: some View {
        HStack(spacing: 6) {
            if coordinator.candidates.isEmpty {
                Text(String(localized: "Draw a symbol, or use the keypad."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(coordinator.candidates, id: \.symbol) { candidate in
                    Button(candidate.symbol) {
                        coordinator.selectCandidate(candidate.symbol)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .frame(height: 28)
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Preview"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Group {
                if let parts = coordinator.longDivisionParts {
                    LongDivisionView(dividend: parts.dividend, divisor: parts.divisor)
                } else {
                    MathLabelView(latex: coordinator.liveLatex, fontSize: 28)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)

            Divider()

            Text(String(localized: "Sakura will read:"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(coordinator.liveLLMText.isEmpty ? "—" : coordinator.liveLLMText)
                .font(.callout.monospaced())
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionButtons: some View {
        HStack {
            Button(String(localized: "Undo")) {
                coordinator.undoLastSymbol()
            }
            Button(String(localized: "Clear")) {
                coordinator.clear()
            }
            Spacer()
            Button(String(localized: "Space")) {
                coordinator.advanceOrCommit()
            }
            .keyboardShortcut(.space, modifiers: [])
            Button(String(localized: "Insert")) {
                coordinator.insert()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!coordinator.canInsert)
            Button(String(localized: "Done")) {
                dismiss()
            }
        }
    }
}
