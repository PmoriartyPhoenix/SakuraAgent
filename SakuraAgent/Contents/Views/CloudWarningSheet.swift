import SwiftUI

/// Shown the first time a cloud connector is enabled: says plainly what
/// leaves this Mac, and defaults to the local-only choice.
struct CloudWarningSheet: View {
    let service: ConnectorService
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(String(localized: "Send data to \(service.displayName)?"), systemImage: "exclamationmark.icloud")
                .font(.title3.bold())
                .foregroundStyle(.orange)
            Text(ConnectorPrivacyDisclosure.summary(for: service))
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "What can be sent:")).font(.headline)
                ForEach(ConnectorPrivacyDisclosure.sentItems(for: service), id: \.self) { item in
                    Label(item, systemImage: "arrow.up.right")
                        .font(.callout)
                }
            }
            Text(String(localized: "Local models stay the default. You can turn this off at any time."))
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                // Keep Local is the default (Cancel) action, per "Ollama first".
                Button(String(localized: "Keep Local Only"), action: onCancel)
                .help(String(localized: "Don't enable this cloud service; keep everything on this Mac"))
                    .keyboardShortcut(.defaultAction)
                Button(String(localized: "Enable \(service.shortName)"), role: .destructive, action: onConfirm)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
