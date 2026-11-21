import SwiftUI

/// Settings' "Check for Ollama and model updates" surface (plan: "opens
/// the Phase 1 console"). Reuses `InstallStepChecklistView`, the shared
/// piece Phase 1 built so the splash screen and the install console never
/// drift apart — this is a third renderer of that same model.
struct UpdateCheckConsoleView: View {
    let coordinator: UpdateCheckCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch coordinator.phase {
            case .idle:
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }

            case .checking:
                ProgressView(String(localized: "Checking..."))

            case .upToDate:
                Text(String(localized: "Everything is up to date."))
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }

            case .updatesAvailable(let ollamaUpdateAvailable, let modelNamesToRecheck):
                if ollamaUpdateAvailable {
                    Text(String(localized: "An Ollama update is available."))
                }
                ForEach(coordinator.runtimeUpdates) { update in
                    Text("\(update.title): \(update.detail)")
                        .font(.callout)
                }
                if !modelNamesToRecheck.isEmpty {
                    Text(String(localized: "Models to re-check: \(modelNamesToRecheck.joined(separator: ", "))"))
                }
                Button(String(localized: "Download updates")) {
                    coordinator.applyUpdates(modelNames: modelNamesToRecheck)
                }

            case .applyingUpdates:
                InstallStepChecklistView(checklist: coordinator.checklist)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(coordinator.consoleLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 100, maxHeight: 160)
                Button(String(localized: "Cancel"), role: .destructive) {
                    coordinator.cancelCurrentAction()
                }

            case .cancelled:
                Text(String(localized: "Cancelled."))
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }

            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }
            }
        }
    }
}
