import SwiftUI

/// Decides what the bottom install bar says. Kept separate from the view so
/// the "which install is running" choice can be unit tested.
enum InstallActivitySummary {
    /// The title for the install in progress, or `nil` when nothing is installing.
    /// Earlier arguments win when more than one install runs at once.
    static func title(
        isStartupInstallRunning: Bool,
        optionalModelPullName: String?,
        isSympyInstalling: Bool,
        isMathStepsInstalling: Bool,
        isUpgrading: Bool,
        isSearchSetupRunning: Bool
    ) -> String? {
        if isStartupInstallRunning { return String(localized: "Installing…") }
        if let optionalModelPullName { return String(localized: "Downloading \(optionalModelPullName)…") }
        if isSympyInstalling { return String(localized: "Installing equation solving (sympy)…") }
        if isMathStepsInstalling { return String(localized: "Installing step-by-step algebra…") }
        if isUpgrading { return String(localized: "Upgrading…") }
        if isSearchSetupRunning { return String(localized: "Setting up search engine…") }
        return nil
    }
}

/// A progress bar pinned to the bottom of the window while an install runs,
/// with a toggle that reveals the live console output in a box above it.
/// The bar is indeterminate because installers (brew, pip, ollama pull) don't
/// report a reliable overall fraction.
struct InstallActivityBarView: View {
    let title: String
    let lines: [String]

    /// Whether the console box is open. Remembered across launches.
    @AppStorage("SakuraAgent.installConsoleExpanded") private var isConsoleExpanded = false

    private static var bottomAnchorID: String { "install-activity-console-bottom" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isConsoleExpanded {
                consoleBox
            }
            HStack(spacing: 10) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    isConsoleExpanded.toggle()
                } label: {
                    Label(
                        isConsoleExpanded ? String(localized: "Hide output") : String(localized: "Show output"),
                        systemImage: isConsoleExpanded ? "chevron.down" : "chevron.up"
                    )
                    .font(.caption)
                }
                .help(String(localized: "Show or hide the install output"))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            ProgressView()
                .progressViewStyle(.linear)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .animation(.easeInOut(duration: 0.2), value: isConsoleExpanded)
    }

    /// Scrolling monospaced output that follows the newest line.
    private var consoleBox: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if lines.isEmpty {
                        Text(String(localized: "No output yet."))
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomAnchorID)
                }
                .font(.system(.caption2, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            // The console follows the newest line on its own, so it needs no scrollbar.
            .scrollIndicators(.hidden)
            .onChange(of: lines.count) { _, _ in
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        }
        .frame(height: 140)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
