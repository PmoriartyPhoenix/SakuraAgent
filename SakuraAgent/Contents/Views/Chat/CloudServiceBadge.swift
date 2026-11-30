import SwiftUI

/// Small corner marker showing which cloud service handled part of a turn.
/// Only ever drawn for cloud services — all-local turns show nothing.
struct CloudServiceBadge: View {
    let service: ConnectorService

    var body: some View {
        Label(service.shortName, systemImage: service.symbolName)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.orange.opacity(0.18)))
            .foregroundStyle(.orange)
            .accessibilityLabel(String(localized: "Cloud service: \(service.displayName)"))
    }
}

/// What a finished turn sent off this Mac, shown under the reply.
struct CloudTransmissionSummaryView: View {
    let transmissions: [CloudTransmission]

    var body: some View {
        if !transmissions.isEmpty {
            HStack(spacing: 6) {
                ForEach(transmissions, id: \.service) { transmission in
                    CloudServiceBadge(service: transmission.service)
                    Text(transmission.includedImage
                         ? String(localized: "received your question and an image")
                         : String(localized: "received your question"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 4)
        }
    }

    /// Plain-text form of the same disclosure, for tests and accessibility.
    static func summaryText(for transmissions: [CloudTransmission]) -> String {
        transmissions.map { transmission in
            "\(transmission.service.displayName): \(transmission.includedImage ? "question + image" : "question")"
        }.joined(separator: "; ")
    }
}

/// Shown above the input box while a cloud service is eligible for the next
/// send (connector enabled and the mode allows cloud). Dismiss hides it
/// for this chat session; the in-use badges still appear on any turn that
/// actually used cloud.
struct CloudEligibilityBanner: View {
    let services: [ConnectorService]
    let onDismiss: () -> Void

    var body: some View {
        if !services.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange)
                Text(String(localized: "Your next question may be sent to:")).font(.caption)
                ForEach(services) { CloudServiceBadge(service: $0) }
                Spacer()
                Button(String(localized: "Dismiss"), action: onDismiss).help(String(localized: "Hide this notice")).buttonStyle(.borderless).font(.caption)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.08))
        }
    }
}
