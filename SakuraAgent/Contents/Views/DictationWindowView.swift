import SwiftUI

/// Opened by the mic button (`MainChatWindowView`) while dictation is
/// active: a large mic glyph in the background, a live waveform driven by
/// `VoiceInputCoordinator.audioLevel`, and the live transcript as
/// `SFSpeechRecognitionEngine` recognizes it.
struct DictationWindowView: View {
    let coordinator: VoiceInputCoordinator

    @State private var levelHistory: [Float] = []
    private static let maxHistoryCount = 60

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Image(systemName: "mic.fill")
                .font(.system(size: 160))
                .foregroundStyle(.secondary.opacity(0.15))

            VStack(spacing: 24) {
                Spacer()
                waveform
                    .frame(height: 80)
                    .padding(.horizontal, 32)
                transcriptView
                doneButton
                Spacer()
            }
            .padding()
        }
        .frame(minWidth: 420, minHeight: 320)
        .onChange(of: coordinator.audioLevel) { _, newLevel in
            levelHistory.append(newLevel)
            if levelHistory.count > Self.maxHistoryCount {
                levelHistory.removeFirst(levelHistory.count - Self.maxHistoryCount)
            }
        }
        .onDisappear {
            levelHistory = []
        }
    }

    /// A mirrored line (one pass left-to-right above the midline, one pass
    /// back below it) reads as a waveform band rather than a single rising
    /// trace — the same trick `LongDivisionView` uses `Canvas`/`Path` for
    /// elsewhere in this app, since neither is expressible as a stock
    /// SwiftUI shape.
    private var waveform: some View {
        Canvas { context, size in
            guard !levelHistory.isEmpty else { return }
            let midY = size.height / 2
            let stepX = size.width / CGFloat(max(levelHistory.count - 1, 1))

            var path = Path()
            for (index, level) in levelHistory.enumerated() {
                let x = CGFloat(index) * stepX
                let y = midY - CGFloat(level) * midY
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            for (index, level) in levelHistory.enumerated().reversed() {
                let x = CGFloat(index) * stepX
                let y = midY + CGFloat(level) * midY
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.closeSubpath()

            context.fill(path, with: .color(.accentColor.opacity(0.6)))
            context.stroke(path, with: .color(.accentColor), lineWidth: 1.5)
        }
    }

    /// Stops dictation and closes this window, keeping whatever's been
    /// recognized so far — `VoiceInputCoordinator`'s `onTranscriptUpdate`
    /// callback has already been writing it live into
    /// `ChatRuntimeCoordinator.viewModel.inputText` as it streamed in, so
    /// there's nothing else to commit here. Without this, closing the
    /// window required going back to the mic button in the main window;
    /// this is the explicit "I'm done talking" affordance for the
    /// dictation window itself.
    private var doneButton: some View {
        Button {
            coordinator.stopListening()
            dismiss()
        } label: {
            Label(String(localized: "Done"), systemImage: "checkmark.circle.fill")
                .font(.title3)
        }
        .help(String(localized: "Stop dictating and close this window"))
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
    }

    @ViewBuilder
    private var transcriptView: some View {
        ScrollView {
            Text(coordinator.transcript.isEmpty ? String(localized: "Listening…") : coordinator.transcript)
                .font(.title3)
                .foregroundStyle(coordinator.transcript.isEmpty ? .secondary : .primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxHeight: 160)
    }
}
