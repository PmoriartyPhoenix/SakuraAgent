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
    /// When it returns a value for a running step, that step shows a progress
    /// circle filled to that fraction instead of an indeterminate spinner.
    var runningProgress: ((String) -> Double?)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(checklist.steps) { step in
                HStack(spacing: 8) {
                    icon(for: step.state, stepID: step.id)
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
    private func icon(for state: InstallStepState, stepID: String) -> some View {
        switch state {
        case .pending:
            ProgressRing(fraction: 0)
        case .running:
            // Every running check gets a progress circle: real progress when the
            // caller supplies it, otherwise an estimate that eases toward full.
            RunningStepRing(providedProgress: { runningProgress?(stepID) })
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

/// A small circular progress indicator filled to `fraction` (0...1).
struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 16, height: 16)
    }
}

/// The circle for one running check. Uses `providedProgress` when it returns
/// a value; otherwise estimates from how long this row has been running,
/// easing toward (but never reaching) full so a slow check never looks done.
struct RunningStepRing: View {
    let providedProgress: () -> Double?
    /// Typical time the estimate is scaled to; only affects animation speed.
    var estimatedSeconds: Double = 8

    @State private var startedAt = Date()

    var body: some View {
        // Redrawn a few times a second so the circle keeps moving.
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            ProgressRing(fraction: providedProgress() ?? Self.estimatedFraction(elapsed: context.date.timeIntervalSince(startedAt), estimatedSeconds: estimatedSeconds))
        }
    }

    static func estimatedFraction(elapsed: TimeInterval, estimatedSeconds: Double) -> Double {
        // 1 - e^(-t/T): fast at first, slowing down, never reaching 1.
        min(1 - exp(-max(elapsed, 0) / max(estimatedSeconds, 0.1)), 0.95)
    }
}
