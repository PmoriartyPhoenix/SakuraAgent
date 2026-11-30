import SwiftUI

/// Shown above the chat when Ollama drops mid-chat (plan: "Error banners
/// for Ollama dropping mid-chat, with a one-click restart prompt").
struct OllamaConnectionBannerView: View {
    let monitor: OllamaConnectionMonitor

    var body: some View {
        if !monitor.isReachable {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text(String(localized: "Ollama stopped responding."))
                Spacer()
                if monitor.isRestarting {
                    ProgressView().controlSize(.small)
                } else {
                    Button(String(localized: "Restart")) {
                        Task { await monitor.restart() }
                    }
                    .help(String(localized: "Restart the Ollama service"))
                }
            }
            .padding(8)
            .background(Color.yellow.opacity(0.15))
            .accessibilityElement(children: .combine)
        }
    }
}
