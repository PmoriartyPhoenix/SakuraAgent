import SwiftUI

/// Shown at launch while `StartupCoordinator` checks Homebrew, Ollama, and
/// the required models — on every launch, not only when something needs
/// fixing (plan, Phase 1). Calls `onReady` once the checks succeed and any
/// optional-model offer has been dismissed.
///
/// Icon: the native Unicode cherry blossom emoji (U+1F338) paired with the
/// SF Symbol `sparkles`, per the Phase 1 artwork decision recorded in the
/// plan — no extra package or asset needed. If a non-emoji-font look is
/// wanted later, swap this for an OpenMoji/Noto Emoji SVG imported into
/// `Assets.xcassets` (see the plan for the exact packages).
struct SplashScreenView: View {
    let coordinator: StartupCoordinator
    let languageController: LanguagePreferenceController
    let onReady: () -> Void

    @State private var titleFadeViewModel = BilingualTitleFadeViewModel()

    var body: some View {
        VStack(spacing: 24) {
            titleIcon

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
        .onChange(of: coordinator.phase) { _, newPhase in
            // Optional models never block startup: only auto-advance past
            // `.ready` when there's nothing being offered. When something is
            // offered, `.ready`'s own view shows a Continue button instead.
            if newPhase == .ready, coordinator.optionalModelNamesAvailable.isEmpty {
                onReady()
            }
        }
    }

    private var titleIcon: some View {
        ZStack(alignment: .topTrailing) {
            Text("🌸")
                .font(.system(size: 64))
            Image(systemName: "sparkles")
                .font(.system(size: 20))
                .foregroundStyle(.yellow)
                .offset(x: 10, y: -6)
        }
        .accessibilityLabel(String(localized: "SakuraAgent"))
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
