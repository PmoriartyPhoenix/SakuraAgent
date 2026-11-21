import SwiftUI

/// One progress circle per setup stage: an empty ring while pending, a ring
/// that fills while running (real progress when measurable, otherwise an
/// estimate), a check when done, an x when failed.
struct SearxngStageProgressView: View {
    let stages: [SearxngSetupStage]
    let statuses: [SearxngSetupStage: SearxngStageStatus]

    var body: some View {
        if !stages.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(stages, id: \.self) { stage in
                    HStack(spacing: 8) {
                        SearxngStageRing(stage: stage, status: statuses[stage] ?? .pending)
                        Text(stage.title).font(.callout)
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct SearxngStageRing: View {
    let stage: SearxngSetupStage
    let status: SearxngStageStatus

    var body: some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .pending:
            ring(fraction: 0)
        case .running:
            // Redraws a few times a second so the estimated ring keeps moving.
            TimelineView(.periodic(from: .now, by: 0.2)) { context in
                ring(fraction: status.fraction(at: context.date, expectedSeconds: stage.expectedSeconds))
            }
        }
    }

    private func ring(fraction: Double) -> some View {
        ProgressRing(fraction: fraction)
    }
}
