import SwiftUI

/// Settings' "Check for Ollama and model updates" surface (plan: "opens
/// the Phase 1 console"). Reuses `InstallStepChecklistView`, the shared
/// piece Phase 1 built so the splash screen and the install console never
/// drift apart — this is a third renderer of that same model.
///
/// Sits on the splash's cherry-tree painting, and every finished step (and
/// the finished check itself) lets blossoms fall. The painting and the petals
/// are the background layer, so the text is always drawn over them.
struct UpdateCheckConsoleView: View {
    let coordinator: UpdateCheckCoordinator

    @State private var petalField = SakuraPetalField()

    /// The painting keeps the splash's proportions, so the canopy and the
    /// petals' release points line up the same way.
    private static let aspectRatio = SplashLayout.windowWidth / SplashLayout.windowHeight
    /// The canopy takes the top of the painting (the splash keeps 272 of 682 points clear).
    private static let canopyFraction = SplashLayout.canopyClearance / SplashLayout.windowHeight

    var body: some View {
        Color.clear
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .overlay { SakuraTreeBackgroundView(petalField: petalField) }
            .overlay {
                GeometryReader { proxy in
                    ScrollView {
                        content
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .padding(.top, proxy.size.height * Self.canopyFraction)
                }
                // The painting is light in both appearances, so the text stays dark on it.
                .foregroundStyle(.black)
                .environment(\.colorScheme, .light)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .onChange(of: succeededStepIDs) { previousIDs, currentIDs in
                // One shower per newly finished step.
                for _ in currentIDs.subtracting(previousIDs) {
                    petalField.releaseBlossoms(at: Date())
                }
            }
            .onChange(of: coordinator.phase) { previousPhase, currentPhase in
                // The check itself is a step too: it finishes with a result.
                if previousPhase == .checking, currentPhase != .checking {
                    petalField.releaseBlossoms(at: Date())
                }
            }
    }

    /// The steps that have finished; a newly finished one lets blossoms fall.
    private var succeededStepIDs: Set<String> {
        var finishedIDs: Set<String> = []
        for step in coordinator.checklist.steps {
            if case .succeeded = step.state { finishedIDs.insert(step.id) }
        }
        return finishedIDs
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch coordinator.phase {
            case .idle:
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }
                .help(String(localized: "Look for newer versions of Ollama and the models"))

            case .checking:
                ProgressView(String(localized: "Checking..."))

            case .upToDate:
                Text(String(localized: "Everything is up to date."))
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }
                .help(String(localized: "Look for newer versions of Ollama and the models"))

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
                .help(String(localized: "Download and install the available updates"))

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
                .help(String(localized: "Stop the update in progress"))

            case .cancelled:
                Text(String(localized: "Cancelled."))
                Button(String(localized: "Check for updates")) {
                    Task { await coordinator.checkForUpdates() }
                }
                .help(String(localized: "Look for newer versions of Ollama and the models"))

            case .failed(let message):
                Text(String(localized: "The update has errors."))
                    .font(.headline)
                Text(message)
                    .foregroundStyle(.red)
                HStack {
                    Button(String(localized: "Check for updates")) {
                        Task { await coordinator.checkForUpdates() }
                    }
                    .help(String(localized: "Look for newer versions of Ollama and the models"))
                    Button(String(localized: "Continue")) {
                        coordinator.dismissFailure()
                    }
                    .help(String(localized: "Close this and continue"))
                }
            }
        }
    }
}
