import SwiftUI
import AppKit

/// Merges the startup tasks' output into one list, with a muted heading
/// before each source so it's clear where a line came from.
enum SplashConsoleLines {
    static func combine(startup: [String], searchEngine: [String]) -> [String] {
        var lines: [String] = []
        if !startup.isEmpty {
            lines.append("— Setup —")
            lines.append(contentsOf: startup)
        }
        if !searchEngine.isEmpty {
            lines.append("— Search engine —")
            lines.append(contentsOf: searchEngine)
        }
        return lines
    }
}

/// The muted console that slides out on the right of the splash screen.
struct SplashConsolePanelView: View {
    let lines: [String]

    private static var bottomAnchorID: String { "splash-console-bottom" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(localized: "Console"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                }
                .help(String(localized: "Copy the console output"))
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .disabled(lines.isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)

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
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                // The console follows the newest line on its own, so it needs no scrollbar.
                .scrollIndicators(.hidden)
                .onChange(of: lines.count) { _, _ in
                    proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(.quaternary.opacity(0.5))
    }
}
