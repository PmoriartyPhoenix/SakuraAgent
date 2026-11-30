import SwiftUI

/// Shown on the splash when startup finds the private search engine not
/// installed: says what installing does, and offers Install / Not now. If
/// Python is the blocker it shows the Homebrew / how-to help instead of a
/// dead end.
struct SearchEngineSetupPromptView: View {
    let coordinator: StartupCoordinator

    var body: some View {
        if coordinator.isSearchInstallOffered {
            VStack(alignment: .leading, spacing: 8) {
                Label(String(localized: "Set up web search"), systemImage: "magnifyingglass")
                    .font(.headline)
                Text(String(localized: "Web search uses a private search engine that runs only inside this app. Installing downloads it into the app's own folder; nothing else on your Mac changes."))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                switch coordinator.searchInstallStatus {
                case .installing, .starting:
                    // Shown by the stage circles below the checklist; nothing extra here.
                    EmptyView()
                case .failed(let message) where !coordinator.searchNeedsPython:
                    Text(message).font(.caption).foregroundStyle(.red)
                    actionButtons(installTitle: String(localized: "Try again"))
                default:
                    if coordinator.searchNeedsPython {
                        SearxngPythonHelpView(
                            isHomebrewAvailable: coordinator.isHomebrewAvailableForSearch,
                            onInstallWithHomebrew: { coordinator.installSearchPythonWithHomebrew() }
                        )
                        HStack {
                            Spacer()
                            Button(String(localized: "Not now")) { coordinator.declineSearchInstall() }
                            .help(String(localized: "Skip this for now and continue without it"))
                        }
                    } else {
                        actionButtons(installTitle: String(localized: "Install search engine"))
                    }
                }
            }
            .padding(12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func actionButtons(installTitle: String) -> some View {
        HStack {
            Spacer()
            Button(String(localized: "Not now")) { coordinator.declineSearchInstall() }
            .help(String(localized: "Skip this for now and continue without it"))
            Button(installTitle) { coordinator.installSearchEngine() }
            .help(String(localized: "Install the built-in search engine so the assistant can search the web"))
                .keyboardShortcut(.defaultAction)
        }
    }
}
