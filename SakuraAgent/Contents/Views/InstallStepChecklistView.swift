import SwiftUI

/// Renders an `InstallStepChecklist` as a list of rows, each with an icon for
/// its current state. Shared by `SplashScreenView` and
/// `InstallProgressConsoleView` so the two surfaces never drift apart.
///
/// `onRetry`/`onDismiss` are only passed by `SplashScreenView`, for its
/// non-blocking checks (kanji data, update check) that can fail without
/// blocking startup: a failed row there shows inline Retry/Dismiss buttons.
/// `InstallProgressConsoleView` leaves both `nil` — its failures already
/// have a phase-level Retry button, so no per-row action is offered.
struct InstallStepChecklistView: View {
    let checklist: InstallStepChecklist
    var onRetry: ((String) -> Void)? = nil
    var onDismiss: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(checklist.steps) { step in
                HStack(spacing: 8) {
                    icon(for: step.state)
                    Text(step.title)
                    Spacer()
                    if case .failed = step.state {
                        if let onRetry {
                            Button(String(localized: "Retry")) { onRetry(step.id) }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                        }
                        if let onDismiss {
                            Button(String(localized: "Dismiss")) { onDismiss(step.id) }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                        }
                    }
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
