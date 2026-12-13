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
        if isStartupInstallRunning { return appString("Installing…") }
        if let optionalModelPullName { return appString("Downloading \(optionalModelPullName)…") }
        if isSympyInstalling { return appString("Installing equation solving (sympy)…") }
        if isMathStepsInstalling { return appString("Installing step-by-step algebra…") }
        if isUpgrading { return appString("Upgrading…") }
        if isSearchSetupRunning { return appString("Setting up search engine…") }
        return nil
    }
}

/// A progress bar pinned to the bottom of the window while an install runs,
/// with a toggle that reveals the live console output in a box above it.
/// The bar fills with the real download progress when there is one (the
/// Ollama download and model pulls report it); other installs don't report a
/// fraction, so the bar then just shows that work is happening.
struct InstallActivityBarView: View {
    let title: String
    let lines: [String]
    /// Real progress (0...1) of the download in progress, or `nil` when unknown.
    var fraction: Double? = nil

    /// Whether the console box is open. Not remembered: every install starts
    /// with it closed, and only the console button opens it.
    @State private var isConsoleExpanded = false

    private static var bottomAnchorID: String { "install-activity-console-bottom" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isConsoleExpanded {
                consoleBox
            }
            HStack(spacing: 10) {
                Text(fraction.map { "\(title) \(Int($0 * 100))%" } ?? title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    isConsoleExpanded.toggle()
                } label: {
                    Label(
                        isConsoleExpanded ? appString("Hide output") : appString("Show output"),
                        systemImage: isConsoleExpanded ? "chevron.down" : "chevron.up"
                    )
                    .font(.caption)
                }
                .help(appString("Show or hide the install output"))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .accessibilityLabel(title)
                .accessibilityValue(fraction.map { "\(Int($0 * 100))%" } ?? "")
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
                        Text(appString("No output yet."))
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
