import SwiftUI

/// The finished status check: one row per thing that was tested, with the
/// overall verdict on top. Cloud rows carry the usual cloud badge.
struct StatusCheckResultView: View {
    let steps: [StatusCheckStep]
    let onClose: () -> Void

    var body: some View {
        let summary = StatusCheckRunner.summary(of: steps)
        VStack(alignment: .leading, spacing: 12) {
            Label(summary.text, systemImage: Self.symbolName(for: summary.outcome))
                .font(.headline)
                .foregroundStyle(Self.color(for: summary.outcome))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(steps) { step in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: Self.symbolName(for: step.outcome))
                                .foregroundStyle(Self.color(for: step.outcome))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    if step.service.isCloud { CloudServiceBadge(service: step.service) }
                                    Text(step.title).font(.subheadline.weight(.medium))
                                }
                                Text(step.detail).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(step.title): \(step.detail)")
                    }
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Done"), action: onClose)
                .help(String(localized: "Close this result"))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 380, minHeight: 280)
    }

    private static func symbolName(for outcome: StatusCheckOutcome) -> String {
        switch outcome {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failed: return "xmark.octagon.fill"
        }
    }

    private static func color(for outcome: StatusCheckOutcome) -> Color {
        switch outcome {
        case .ok: return .green
        case .warning: return .orange
        case .failed: return .red
        }
    }
}

extension View {
    /// Presents the finished status check while `steps` is non-nil. A
    /// separate modifier (not an inline `.sheet`) keeps the main chat
    /// window's already long modifier chain quick for the compiler to check.
    func statusCheckResultSheet(steps: Binding<[StatusCheckStep]?>) -> some View {
        sheet(isPresented: Binding(get: { steps.wrappedValue != nil }, set: { if !$0 { steps.wrappedValue = nil } })) {
            if let current = steps.wrappedValue {
                StatusCheckResultView(steps: current) { steps.wrappedValue = nil }
            }
        }
    }
}
