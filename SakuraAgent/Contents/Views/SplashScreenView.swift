import SwiftUI

/// Shown at launch while `StartupCoordinator` checks Homebrew, Ollama, and
/// the required models — on every launch, not only when something needs
/// fixing (plan, Phase 1). Calls `onReady` once the checks succeed and any
/// optional-model offer has been dismissed.
///
/// Stays visible for at least `SplashDismissalPolicy`'s minimum duration
/// even when every check passes instantly — otherwise `.checking` → `.ready`
/// can resolve inside a single SwiftUI frame and this screen is never
/// actually seen. `StartupCoordinator`'s own `stepPacingDelay` holds each
/// checklist item visible in turn for the same reason.
///
/// Icon: `SplashLogoView` (the native cherry blossom emoji on a soft
/// gradient badge, with an SF Symbol `sparkles` accent) — no extra package
/// or asset needed, per the Phase 1 artwork decision recorded in the plan.
struct SplashScreenView: View {
    let coordinator: StartupCoordinator
    let languageController: LanguagePreferenceController
    let onReady: () -> Void

    @State private var titleFadeViewModel = BilingualTitleFadeViewModel()
    private let dismissalPolicy = SplashDismissalPolicy()
    private let launchDate = Date()

    /// Whether the console panel is slid out on the right. Remembered across launches.
    @AppStorage("SakuraAgent.splashConsoleVisible") private var isConsoleVisible = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 0) {
                mainColumn
                // The panel sliding in squeezes the main column to the left.
                if isConsoleVisible {
                    SplashConsolePanelView(lines: consoleOutputLines)
                        .frame(width: 320)
                        .transition(.move(edge: .trailing))
                }
            }
            consoleToggleButton
        }
        .animation(.easeInOut(duration: 0.25), value: isConsoleVisible)
    }

    private var consoleToggleButton: some View {
        Button {
            isConsoleVisible.toggle()
        } label: {
            Image(systemName: isConsoleVisible ? "sidebar.trailing" : "terminal")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .padding(10)
        .help(isConsoleVisible ? String(localized: "Hide console") : String(localized: "Show console"))
        .accessibilityLabel(isConsoleVisible ? String(localized: "Hide console") : String(localized: "Show console"))
    }

    /// Output from every long-running startup task, labelled by source.
    private var consoleOutputLines: [String] {
        SplashConsoleLines.combine(
            startup: coordinator.consoleLines,
            searchEngine: coordinator.searchInstallConsoleLines
        )
    }

    private var mainColumn: some View {
        ScrollView {
            VStack(spacing: 24) {
                SplashLogoView()

                BilingualTitleFadeView(
                    viewModel: titleFadeViewModel,
                    resolvedLanguage: languageController.preference.resolvedLanguage
                )

                // The checklist and the search-engine stage circles read as one list, so
                // they sit close together instead of 24pt apart.
                VStack(alignment: .leading, spacing: 8) {
                    InstallStepChecklistView(
                        checklist: coordinator.checklist,
                        onRetry: { coordinator.retryFailedStep($0) },
                        onDismiss: { coordinator.dismissFailedStep($0) },
                        runningProgress: { coordinator.runningProgress(forStep: $0) }
                    )
                    if coordinator.isSearchSetupInProgress {
                        SearxngStageProgressView(stages: coordinator.searchSetupStages, statuses: coordinator.searchSetupStageStatuses)
                    }
                }
                .frame(maxWidth: 320)

                // Conditional here, not inside the view: a child that draws nothing
                // would still take a 24pt VStack spacing slot, leaving a blank gap.
                if coordinator.isSearchInstallOffered {
                    SearchEngineSetupPromptView(coordinator: coordinator)
                        .frame(maxWidth: 360)
                }

                actionArea
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 380, minHeight: 360, maxHeight: 600)
        .task {
            await coordinator.start()
        }
        .task {
            await coordinator.fetchKanjiGradeDataIfNeeded()
        }
        .task {
            await coordinator.fetchDictionaryDataIfNeeded()
        }
        .task {
            await coordinator.checkSympyAvailabilityIfNeeded()
        }
        .task {
            await coordinator.checkMathStepsAvailabilityIfNeeded()
        }
        .task {
            await coordinator.checkForOllamaUpdatesIfNeeded()
        }
        .task {
            await coordinator.maintainUserPreferenceMemoryIfNeeded()
        }
        .task {
            await coordinator.checkSearxngIfNeeded()
        }
        .sheet(isPresented: Binding(
            get: { coordinator.isCoveragePromptVisible },
            set: { if !$0 { coordinator.declineCoveragePrompt() } }
        )) {
            MissingModelsPromptView(coordinator: coordinator)
        }
        .onChange(of: coordinator.phase) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.hasCheckedSympyAvailability) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.hasCheckedMathStepsAvailability) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.hasFinishedUpdateCheck) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.isUpgradeOffered) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.hasCheckedSearxngInstallation) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.optionalModelNamesAvailable) { _, _ in attemptAutoAdvance() }
        .onChange(of: coordinator.checklist.steps) { _, _ in attemptAutoAdvance() }
    }

    /// Optional models, the sympy offer, and any failed non-blocking check
    /// never block startup, but they do hold the splash screen on screen:
    /// only auto-advance past `.ready` when nothing is being offered and
    /// every checklist row is green. When something is offered or a row
    /// failed, `.ready`'s own view shows a Continue button (and the failed
    /// row itself offers Retry/Dismiss) instead. These are populated by
    /// concurrent, non-blocking `.task`s that can resolve at any time
    /// relative to `phase` reaching `.ready`, so this re-checks on every
    /// relevant change, not just the `phase` transition itself — including
    /// waiting for the sympy check to actually finish before treating "not
    /// offered yet" as "nothing to offer."
    private func attemptAutoAdvance() {
        guard
            coordinator.phase == .ready,
            coordinator.optionalModelNamesAvailable.isEmpty,
            coordinator.hasCheckedSympyAvailability,
            !coordinator.isSympyInstallOffered,
            coordinator.hasCheckedMathStepsAvailability,
            !coordinator.isMathStepsInstallOffered,
            coordinator.hasFinishedUpdateCheck,
            !coordinator.isUpgradeOffered,
            coordinator.hasCheckedSearxngInstallation,
            !coordinator.checklist.hasFailure
        else { return }
        let remainingDelay = dismissalPolicy.remainingDelay(launchDate: launchDate, now: Date())
        Task {
            if remainingDelay > 0 {
                try? await Task.sleep(for: .seconds(remainingDelay))
            }
            onReady()
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        switch coordinator.phase {
        case .checking:
            ProgressView(String(localized: "Checking..."))

        case .homebrewMissing:
            VStack(spacing: 8) {
                Text("Homebrew wasn't found.")
                Text("Install it from brew.sh, then relaunch SakuraAgent.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

        case .promptInstallOllama:
            VStack(spacing: 8) {
                Text("Ollama isn't installed.")
                Button(String(localized: "Install Ollama")) {
                    coordinator.userConfirmedInstallOllama()
                }
                Button(String(localized: "Not now")) {
                    coordinator.userDeclinedInstallOllama()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

        case .declinedInstallOllama:
            VStack(spacing: 8) {
                Text("SakuraAgent needs Ollama installed to work.")
                Text("You can install it anytime and retry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Retry")) { Task { await coordinator.retry() } }
            }
            .multilineTextAlignment(.center)

        case .promptStartOllama:
            VStack(spacing: 8) {
                Text("Ollama isn't running.")
                Button(String(localized: "Start Ollama with Homebrew")) {
                    coordinator.userConfirmedStartOllama()
                }
                Button(String(localized: "Not now")) {
                    coordinator.userDeclinedStartOllama()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

        case .declinedStartOllama:
            VStack(spacing: 8) {
                Text("SakuraAgent needs Ollama running to work.")
                Text("You can start it anytime and retry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Retry")) { Task { await coordinator.retry() } }
            }
            .multilineTextAlignment(.center)

        case .promptPullMissingModels(let missing):
            VStack(spacing: 8) {
                Text("Missing models: \(missing.joined(separator: ", "))")
                    .multilineTextAlignment(.center)
                Button(String(localized: "Download missing models")) {
                    coordinator.userConfirmedPullMissingModels()
                }
            }

        case .installingOllama, .startingOllama, .pullingModels:
            InstallProgressConsoleView(coordinator: coordinator)

        case .cancelled:
            VStack(spacing: 8) {
                Text("Cancelled.")
                Button(String(localized: "Retry")) { Task { await coordinator.retry() } }
            }

        case .failed(let message):
            VStack(spacing: 8) {
                Text(message)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                Button(String(localized: "Retry")) { Task { await coordinator.retry() } }
            }

        case .ready:
            readyView
        }
    }

    /// Shown when `phase == .ready`. If nothing is offered and every
    /// checklist row is green, this never actually renders — `onChange`
    /// above calls `onReady()` first. Otherwise this stays up so the
    /// checklist's own Retry/Dismiss buttons (for a failed row) or this
    /// view's Continue button (manual override) can get the user past it.
    @ViewBuilder
    private var readyView: some View {
        if coordinator.optionalModelNamesAvailable.isEmpty && !coordinator.isSympyInstallOffered && !coordinator.isMathStepsInstallOffered && !coordinator.isUpgradeOffered && coordinator.hasFinishedUpdateCheck && !coordinator.checklist.hasFailure {
            EmptyView()
        } else {
            VStack(spacing: 8) {
                if !coordinator.optionalModelNamesAvailable.isEmpty {
                    Text("Optional models available")
                        .font(.headline)
                    ForEach(coordinator.optionalModelNamesAvailable, id: \.self) { modelName in
                        HStack {
                            Text(modelName)
                            Spacer()
                            if coordinator.optionalModelPullInProgress == modelName {
                                ProgressView().controlSize(.small)
                            } else {
                                Button(String(localized: "Download")) {
                                    coordinator.userConfirmedPullOptionalModel(modelName)
                                }
                                .disabled(coordinator.optionalModelPullInProgress != nil)
                            }
                        }
                    }
                }
                if coordinator.isSympyInstallOffered {
                    HStack {
                        Text(String(localized: "Equation solving (sympy) not installed"))
                        Spacer()
                        if coordinator.isSympyInstallInProgress {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(String(localized: "Install")) {
                                coordinator.userConfirmedInstallSympy()
                            }
                        }
                    }
                }
                if coordinator.isMathStepsInstallOffered {
                    mathStepsOffer
                }
                if coordinator.isUpgradeOffered {
                    HStack {
                        Text(String(localized: "Updates available: \(coordinator.upgradeOfferSummary.joined(separator: ", "))"))
                        Spacer()
                        if coordinator.isUpgradeInProgress {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(String(localized: "Upgrade")) { coordinator.userConfirmedUpgrade() }
                        }
                    }
                } else if !coordinator.hasFinishedUpdateCheck {
                    // The update check talks to Homebrew and can take a while; never trap the user on it.
                    Text(String(localized: "Checking for updates…")).font(.caption).foregroundStyle(.secondary)
                }
                Button(String(localized: "Continue")) { onReady() }
                    .padding(.top, 4)
            }
            .frame(maxWidth: 320)
        }
    }

    /// The optional step-by-step algebra tools: a plain Install button when
    /// Node is present, otherwise the Homebrew / "how to get Node" help.
    @ViewBuilder
    private var mathStepsOffer: some View {
        if coordinator.mathStepsNeedsNode {
            NodeSetupHelpView(
                isHomebrewAvailable: coordinator.isHomebrewAvailableForNode,
                isInstalling: coordinator.isMathStepsInstallInProgress,
                onInstallWithHomebrew: { coordinator.userConfirmedInstallNodeWithHomebrew() }
            )
        } else {
            HStack {
                Text(String(localized: "Step-by-step algebra not installed"))
                Spacer()
                if coordinator.isMathStepsInstallInProgress {
                    ProgressView().controlSize(.small)
                } else {
                    Button(String(localized: "Install")) { coordinator.userConfirmedInstallMathSteps() }
                }
            }
        }
    }
}
