import SwiftUI

/// Settings' "Startup Status" section: the same checklist
/// `SplashScreenView` shows at launch, plus the private search engine's own
/// status and controls — a third renderer of `InstallStepChecklistView`,
/// same idea as `UpdateCheckConsoleView`.
struct StartupStatusSectionView: View {
    let startupCoordinator: StartupCoordinator
    let searxngService: SearxngServiceController
    let connectionMonitor: OllamaConnectionMonitor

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
                Text(appString("Ollama"))
                ollamaStatusRow
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Private search engine"))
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
                    Button(appString("Run checks again")) {
                        Task {
                            isRerunningChecks = true
                            await startupCoordinator.rerunAllChecks()
                            isRerunningChecks = false
                        }
                    }
                    .help(appString("Run the startup checks again"))
                }
            }
        }
        .padding(.horizontal, 24)
        // Refresh the Ollama status each time the section is shown.
        .task { await connectionMonitor.checkOnce() }
    }

    /// Mirrors the search engine's row: green "Running" with a Restart button,
    /// or red "Not running" with a Start button.
    @ViewBuilder
    private var ollamaStatusRow: some View {
        HStack {
            if connectionMonitor.isRestarting {
                Text(appString("Starting…"))
                    .foregroundStyle(.secondary)
                Spacer()
                ProgressView().controlSize(.small)
            } else if connectionMonitor.isReachable {
                Text(appString("Running"))
                    .foregroundStyle(.green)
                Spacer()
                Button(appString("Restart")) {
                    Task { await connectionMonitor.restart() }
                }
                .help(appString("Restart the Ollama service"))
            } else {
                Text(appString("Not running"))
                    .foregroundStyle(.red)
                Spacer()
                Button(appString("Start")) {
                    Task { await connectionMonitor.restart() }
                }
                .help(appString("Start the Ollama service"))
            }
        }
    }

    @ViewBuilder
    private var searxngStatusRow: some View {
        switch searxngService.status {
        case .notInstalled:
            HStack {
                Text(appString("Not installed"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(appString("Install")) {
                    Task { await searxngService.install() }
                }
                .help(appString("Install this missing item"))
            }
        case .installing:
            Text(appString("Installing…"))
                .foregroundStyle(.secondary)
        case .starting:
            Text(appString("Starting…"))
                .foregroundStyle(.secondary)
        case .running:
            HStack {
                Text(appString("Running"))
                    .foregroundStyle(.green)
                Spacer()
                Button(appString("Restart")) {
                    Task { await searxngService.restart() }
                }
                .help(appString("Restart the Ollama service"))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(message)
                        .foregroundStyle(.red)
                    Spacer()
                    Button(appString("Retry")) {
                        Task { await searxngService.restart() }
                    }
                    .help(appString("Try this step again"))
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
