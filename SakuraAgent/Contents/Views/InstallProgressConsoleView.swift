import SwiftUI

/// The console pane shown while an install, start, or pull action runs:
/// the checklist, the live command output, and a Cancel button. Per the
/// plan, a cancelled action leaves its step "cancelled" with a Retry path.
struct InstallProgressConsoleView: View {
    let coordinator: StartupCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
            .frame(minHeight: 120, maxHeight: 200)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            if isRunning {
                Button(String(localized: "Cancel"), role: .destructive) {
                    coordinator.cancelCurrentAction()
                }
                .help(String(localized: "Stop the installation in progress"))
            }
        }
        .padding()
    }

    private var isRunning: Bool {
        switch coordinator.phase {
        case .installingOllama, .startingOllama, .pullingModels:
            return true
        default:
            return false
        }
    }
}
