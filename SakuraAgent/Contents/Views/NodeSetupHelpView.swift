import SwiftUI
import AppKit

/// Shown when the step-by-step algebra tools can't be installed because Node
/// is missing or too old. Offers the Homebrew install when Homebrew exists,
/// and always a plain explanation of other ways to get Node — never installs
/// anything unasked. Mirrors `SearxngPythonHelpView`.
struct NodeSetupHelpView: View {
    let isHomebrewAvailable: Bool
    let isInstalling: Bool
    let onInstallWithHomebrew: () -> Void

    @State private var isShowingHowTo = false

    static let homebrewCommand = "brew install node"
    static let nodeDownloadURL = URL(string: "https://nodejs.org/en/download")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(String(localized: "Step-by-step algebra needs Node.js \(NodeCommandRunner.minimumMajorVersion) or newer"), systemImage: "exclamationmark.triangle")
                .font(.callout.bold())
            HStack {
                if isHomebrewAvailable {
                    if isInstalling {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(String(localized: "Install Node with Homebrew"), action: onInstallWithHomebrew)
                        .help(String(localized: "Install Node using Homebrew"))
                    }
                }
                Button(String(localized: "How to get Node")) { isShowingHowTo.toggle() }
                    .popover(isPresented: $isShowingHowTo) { howToContent }
            }
            if !isHomebrewAvailable {
                Text(String(localized: "Homebrew isn't installed, so the one-click option isn't available."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var howToContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Get Node.js")).font(.headline)
            Text(String(localized: "Option 1 — the official installer")).font(.subheadline.bold())
            Link(String(localized: "Download Node.js (nodejs.org)"), destination: Self.nodeDownloadURL)
            .help(String(localized: "Open the download page in your browser"))
            Text(String(localized: "Option 2 — Homebrew, in Terminal")).font(.subheadline.bold())
            HStack {
                Text(Self.homebrewCommand).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button(String(localized: "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.homebrewCommand, forType: .string)
                }
            }
            Text(String(localized: "The current release (Node 26 at the time of writing) is installed. Afterwards relaunch SakuraAgent, or press Run checks again in Settings."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 360)
    }
}
