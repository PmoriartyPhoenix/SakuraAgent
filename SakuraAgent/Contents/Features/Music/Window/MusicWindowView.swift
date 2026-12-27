import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The Music window: one place for Play Along, Learn to Write, Transcribe (when allowed), Tune, Find and Scan.
/// Leaving a part, or closing the window, stops the microphone.
struct MusicWindowView: View {
    @State private var model = MusicWindowModel()
    @State private var finding: FindSheetMusicModel

    /// - Parameter makeFinder: builds the sheet-music search over the app's private search engine.
    init(makeFinder: () -> SheetMusicFinder) {
        _finding = State(initialValue: FindSheetMusicModel(finder: makeFinder(), openInBrowser: FindSheetMusicModel.openInBrowser))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.shouldSuggestTuning { tuneBanner }
            content
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Picker(appString("Part"), selection: $model.tab) {
                ForEach(model.availableTabs) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 520)
            Spacer()
            Text(model.score?.title ?? appString("No piece open")).foregroundStyle(.secondary).lineLimit(1)
            Menu(appString("Open")) {
                Button(appString("File…"), action: chooseFile)
                Divider()
                ForEach(BundledSampleScores.all, id: \.resourceName) { sample in
                    Button(sample.title) { Task { await model.openSample(sample) } }
                }
            }
            .fixedSize()
        }
        .padding(8)
    }

    private var tuneBanner: some View {
        HStack {
            Image(systemName: "tuningfork")
            Text(appString("Tune first? It helps the notes be heard correctly."))
            Spacer()
            Button(appString("Open the tuner")) { model.goToTuner() }
            Button(appString("Not now")) { model.dismissTunePrompt() }
        }
        .padding(8)
        .background(.yellow.opacity(0.15))
    }

    @ViewBuilder
    private var content: some View {
        if let message = model.message {
            Text(message).foregroundStyle(.orange).padding(8)
        }
        switch model.tab {
        case .playAlong:
            if let score = model.score {
                PlayAlongView(score: score).id(model.scoreVersion)
            } else {
                needsPiece
            }
        case .learnToWrite:
            LearnToWriteView()
        case .compose:
            ComposeView(instrument: MusicSettings().defaultInstrument)
        case .transcribe:
            TranscribeView { model.use($0) }
        case .tune:
            TunerView()
        case .find:
            FindSheetMusicView(
                model: finding,
                instrument: MusicSettings().defaultInstrument == .clarinet ? .clarinet : .piano,
                onOutcome: { model.handle($0) }
            )
        case .scan:
            ScanSheetMusicView(fileToScan: model.fileToScan, onUseScore: { model.use($0) })
        }
    }

    private var needsPiece: some View {
        VStack(spacing: 10) {
            Spacer()
            Text(appString("Open a piece to play along with.")).font(.title3)
            Text(appString("Use Open above, or look for one in Find or Scan.")).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// `NSOpenPanel`, not `.fileImporter`, like the app's other pickers.
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ScoreImporter.supportedFileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.open(file: url) }
    }
}

#Preview("Music window") {
    MusicWindowView(makeFinder: {
        SheetMusicFinder(webSearch: { _, _ in [] })
    })
    .frame(width: 900, height: 600)
}
