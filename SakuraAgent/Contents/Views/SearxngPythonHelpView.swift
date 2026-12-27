import SwiftUI
import AppKit

/// Shown when search can't be installed because no Python 3.10+ is on the
/// Mac. Offers the Homebrew install when Homebrew exists, and always a plain
/// explanation of other ways to get Python — never installs anything unasked.
struct SearxngPythonHelpView: View {
    let isHomebrewAvailable: Bool
    let onInstallWithHomebrew: () -> Void

    @State private var isShowingHowTo = false
    @State private var isShowingSourcePicker = false
    @State private var runtimeModel = RuntimeSettingsModel()

    static let homebrewCommand = "brew install python@3.13"
    static let pythonDownloadURL = URL(string: "https://www.python.org/downloads/macos/")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(appString("Web search needs Python 3.10 or newer"), systemImage: "exclamationmark.triangle")
                .font(.callout.bold())
            HStack {
                if isHomebrewAvailable {
                    Button(appString("Install Python with Homebrew"), action: onInstallWithHomebrew)
                    .help(appString("Install Python using Homebrew"))
                }
                Button(appString("Choose where Python comes from…")) { isShowingSourcePicker = true }
                    .sheet(isPresented: $isShowingSourcePicker) {
                        RuntimeSourcePickerView(kind: .python, model: runtimeModel) { isShowingSourcePicker = false }
                    }
                Button(appString("How to get Python")) { isShowingHowTo.toggle() }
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
            Text(appString("Get Python 3.10 or newer")).font(.headline)
            Text(appString("Option 1 — the official installer"))
                .font(.subheadline.bold())
            Link(appString("Download Python for macOS (python.org)"), destination: Self.pythonDownloadURL)
                .help(appString("Open the download page in your browser"))
            Text(appString("Option 2 — Homebrew, in Terminal"))
                .font(.subheadline.bold())
            HStack {
                Text(Self.homebrewCommand).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button(appString("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.homebrewCommand, forType: .string)
                }
            }
            Text(appString("Apple's built-in python3 is often older than 3.10. When Python is installed, press Retry (or Run checks again in Settings) to finish setting up search."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 360)
    }
}
