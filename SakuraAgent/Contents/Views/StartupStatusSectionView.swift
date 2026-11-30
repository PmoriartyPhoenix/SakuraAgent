import SwiftUI

/// Settings' "Startup Status" section: the same checklist
/// `SplashScreenView` shows at launch, plus the private search engine's own
/// status and controls — a third renderer of `InstallStepChecklistView`,
/// same idea as `UpdateCheckConsoleView`.
struct StartupStatusSectionView: View {
    let startupCoordinator: StartupCoordinator
    let searxngService: SearxngServiceController

    @State private var isRerunningChecks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InstallStepChecklistView(
                checklist: startupCoordinator.checklist,
                onRetry: { startupCoordinator.retryFailedStep($0) },
                onDismiss: { startupCoordinator.dismissFailedStep($0) },
                runningProgress: { startupCoordinator.runningProgress(forStep: $0) }
            )

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Private search engine"))
                searxngStatusRow
                if startupCoordinator.searchNeedsPython {
                    SearxngPythonHelpView(
                        isHomebrewAvailable: startupCoordinator.isHomebrewAvailableForSearch,
                        onInstallWithHomebrew: { startupCoordinator.installSearchPythonWithHomebrew() }
                    )
                }
                if case .installing = searxngService.status {
                    SearxngStageProgressView(stages: searxngService.activeStages, statuses: searxngService.stageStatuses)
                    consoleView
                } else if case .starting = searxngService.status {
                    SearxngStageProgressView(stages: searxngService.activeStages, statuses: searxngService.stageStatuses)
                    consoleView
                }
            }

            Divider()

            HStack {
                if isRerunningChecks {
                    ProgressView().controlSize(.small)
                } else {
                    Button(String(localized: "Run checks again")) {
                        Task {
                            isRerunningChecks = true
                            await startupCoordinator.rerunAllChecks()
                            isRerunningChecks = false
                        }
                    }
                    .help(String(localized: "Run the startup checks again"))
                }
            }
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var searxngStatusRow: some View {
        switch searxngService.status {
        case .notInstalled:
            HStack {
                Text(String(localized: "Not installed"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Install")) {
                    Task { await searxngService.install() }
                }
                .help(String(localized: "Install this missing item"))
            }
        case .installing:
            Text(String(localized: "Installing…"))
                .foregroundStyle(.secondary)
        case .starting:
            Text(String(localized: "Starting…"))
                .foregroundStyle(.secondary)
        case .running:
            HStack {
                Text(String(localized: "Running"))
                    .foregroundStyle(.green)
                Spacer()
                Button(String(localized: "Restart")) {
                    Task { await searxngService.restart() }
                }
                .help(String(localized: "Restart the Ollama service"))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(message)
                        .foregroundStyle(.red)
                    Spacer()
                    Button(String(localized: "Retry")) {
                        Task { await searxngService.restart() }
                    }
                    .help(String(localized: "Try this step again"))
                }
            }
        }
    }

    private var consoleView: some View {
        ScrollView {
            Text(searxngService.consoleLines.joined(separator: "\n"))
                .font(.system(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .frame(minHeight: 100, maxHeight: 160)
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
    }
}
