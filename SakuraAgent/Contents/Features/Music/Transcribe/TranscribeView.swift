import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Transcribe: record or choose a recording and get the notes as a score to check. It is a best guess, and
/// says so; it is only usable when the setting "Allow automatic transcription" is on.
struct TranscribeView: View {
    @State private var model = TranscribeModel()
    /// Called with the transcribed score when the person chooses to correct and use it.
    var onUseScore: (MusicScore) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(appString("Transcribe")).font(.title3.bold())
            if model.isAllowed {
                Text(appString("The notes are worked out on this Mac and are a best guess. Check them before you use them."))
                    .font(.caption).foregroundStyle(.secondary)
                content
            } else {
                Text(appString("Automatic transcription is turned off. You can turn it on in Settings > Music."))
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .onDisappear { model.stopEverything() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .idle:
            Picker(appString("Instrument"), selection: $model.choice) {
                ForEach(InstrumentChoice.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .frame(maxWidth: 280)
            HStack {
                Button(appString("Record")) { model.startRecording() }
                Button(appString("Choose a recording…"), action: chooseFile)
            }
        case .recording:
            HStack {
                Image(systemName: "record.circle").foregroundStyle(.red)
                Text(appString("Recording… \(Int(model.recordedSeconds)) seconds"))
                Button(appString("Stop and transcribe")) { model.stopRecording() }
            }
        case .transcribing(let progress):
            ProgressView(appString("Finding the notes…"), value: progress)
        case .review:
            review
        case .failed(let message):
            Text(message).foregroundStyle(.orange)
            Button(appString("Try again")) { model.reset() }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let result = model.result {
                Text(summary(of: result)).font(.headline)
                ScoreSheetView(score: result.score)
                HStack {
                    Button(appString("Correct and use")) { onUseScore(result.score) }
                    Button(appString("Transcribe another")) { model.reset() }
                }
            }
        }
    }

    private func summary(of result: TranscriptionResult) -> String {
        let instrument = InstrumentProfile.profile(for: result.instrument).displayName
        return appString("Found \(result.noteCount) notes for \(instrument), about \(Int(result.beatsPerMinute)) beats a minute.")
    }

    /// `NSOpenPanel`, not `.fileImporter`, like the app's other pickers.
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.transcribe(file: url)
    }
}
