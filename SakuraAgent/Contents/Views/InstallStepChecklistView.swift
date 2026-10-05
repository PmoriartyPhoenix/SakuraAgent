import SwiftUI

/// Renders an `InstallStepChecklist` as a list of rows, each with an icon for
/// its current state. Shared by `SplashScreenView` and
/// `InstallProgressConsoleView` so the two surfaces never drift apart.
struct InstallStepChecklistView: View {
    let checklist: InstallStepChecklist

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(checklist.steps) { step in
                HStack(spacing: 8) {
                    icon(for: step.state)
                    Text(step.title)
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(step.title), \(accessibilityDescription(for: step.state))")
            }
        }
    }

    @ViewBuilder
    private func icon(for state: InstallStepState) -> some View {
        switch state {
        case .pending:
            Image(systemName: "circle")
                .foregroundStyle(.secondary)
        case .running:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "minus.circle.fill")
                .foregroundStyle(.secondary)
        }
    }

    private func accessibilityDescription(for state: InstallStepState) -> String {
        switch state {
        case .pending: return String(localized: "pending")
        case .running: return String(localized: "in progress")
        case .succeeded: return String(localized: "done")
        case .failed(let message): return String(localized: "failed, \(message)")
        case .cancelled: return String(localized: "cancelled")
        }
    }
}
