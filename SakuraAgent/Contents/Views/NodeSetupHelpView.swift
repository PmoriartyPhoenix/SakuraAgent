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
    @State private var isShowingSourcePicker = false
    @State private var runtimeModel = RuntimeSettingsModel()

    static let homebrewCommand = "brew install node"
    static let nodeDownloadURL = URL(string: "https://nodejs.org/en/download")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(appString("Step-by-step algebra needs Node.js \(NodeCommandRunner.minimumMajorVersion) or newer"), systemImage: "exclamationmark.triangle")
                .font(.callout.bold())
            HStack {
                if isHomebrewAvailable {
                    if isInstalling {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(appString("Install Node with Homebrew"), action: onInstallWithHomebrew)
                        .help(appString("Install Node using Homebrew"))
                    }
                }
                Button(appString("Choose where Node comes from…")) { isShowingSourcePicker = true }
                    .sheet(isPresented: $isShowingSourcePicker) {
                        RuntimeSourcePickerView(kind: .node, model: runtimeModel) { isShowingSourcePicker = false }
                    }
                Button(appString("How to get Node")) { isShowingHowTo.toggle() }
                    .popover(isPresented: $isShowingHowTo) { howToContent }
            }
            if !isHomebrewAvailable {
                Text(appString("Homebrew isn't installed, so the one-click option isn't available."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var howToContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(appString("Get Node.js")).font(.headline)
            Text(appString("Option 1 — the official installer")).font(.subheadline.bold())
            Link(appString("Download Node.js (nodejs.org)"), destination: Self.nodeDownloadURL)
            .help(appString("Open the download page in your browser"))
            Text(appString("Option 2 — Homebrew, in Terminal")).font(.subheadline.bold())
            HStack {
                Text(Self.homebrewCommand).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button(appString("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.homebrewCommand, forType: .string)
                }
            }
            Text(appString("The current release (Node 26 at the time of writing) is installed. Afterwards relaunch SakuraAgent, or press Run checks again in Settings."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 360)
    }
}
