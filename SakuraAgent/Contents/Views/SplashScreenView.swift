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

    var body: some View {
        VStack(spacing: 24) {
            SplashLogoView()

            BilingualTitleFadeView(
                viewModel: titleFadeViewModel,
                resolvedLanguage: languageController.preference.resolvedLanguage
            )

            InstallStepChecklistView(checklist: coordinator.checklist)
                .frame(maxWidth: 320)

            actionArea
        }
        .padding(32)
        .frame(minWidth: 380, minHeight: 360)
        .task {
            await coordinator.start()
        }
        .task {
            await coordinator.fetchKanjiGradeDataIfNeeded()
        }
        .onChange(of: coordinator.phase) { _, newPhase in
            // Optional models never block startup: only auto-advance past
            // `.ready` when there's nothing being offered. When something is
            // offered, `.ready`'s own view shows a Continue button instead.
            guard newPhase == .ready, coordinator.optionalModelNamesAvailable.isEmpty else { return }
            let remainingDelay = dismissalPolicy.remainingDelay(launchDate: launchDate, now: Date())
            Task {
                if remainingDelay > 0 {
                    try? await Task.sleep(for: .seconds(remainingDelay))
                }
                onReady()
            }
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

    /// Shown when `phase == .ready`. If no optional models are on offer, this
    /// never actually renders — `onChange` above calls `onReady()` first.
    @ViewBuilder
    private var readyView: some View {
        if coordinator.optionalModelNamesAvailable.isEmpty {
            EmptyView()
        } else {
            VStack(spacing: 8) {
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
                Button(String(localized: "Continue")) { onReady() }
                    .padding(.top, 4)
            }
            .frame(maxWidth: 320)
        }
    }
}
