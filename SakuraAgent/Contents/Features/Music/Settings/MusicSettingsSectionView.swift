import SwiftUI

/// Settings > Music: what the Music window starts with. Each choice is saved as soon as it changes.
struct MusicSettingsSectionView: View {
    private let settings = MusicSettings()
    @State private var allowsTranscription: Bool
    @State private var tempoPercent: Int
    @State private var hintLevel: WriteHintLevel
    @State private var waitForMe: Bool
    @State private var countInSeconds: Int
    @State private var promptsToTune: Bool
    @State private var instrument: InstrumentChoice

    init() {
        let stored = MusicSettings()
        _allowsTranscription = State(initialValue: stored.allowsAutomaticTranscription)
        _tempoPercent = State(initialValue: stored.tempoPercent)
        _hintLevel = State(initialValue: stored.hintLevel)
        _waitForMe = State(initialValue: stored.waitForMe)
        _countInSeconds = State(initialValue: stored.countInSeconds)
        _promptsToTune = State(initialValue: stored.promptsToTuneFirst)
        _instrument = State(initialValue: stored.defaultInstrument)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(appString("How the Music window starts. You can still change these there for one practice."))
                .font(.subheadline).foregroundStyle(.secondary)

            Picker(appString("Instrument"), selection: $instrument) {
                Text(InstrumentChoice.piano.displayName).tag(InstrumentChoice.piano)
                Text(InstrumentChoice.clarinet.displayName).tag(InstrumentChoice.clarinet)
            }
            .pickerStyle(.segmented).frame(maxWidth: 320)
            .onChange(of: instrument) { _, value in settings.defaultInstrument = value }

            Stepper(appString("Starting tempo: \(tempoPercent)%"), value: $tempoPercent, in: MusicSettings.tempoPercentRange, step: 5)
                .onChange(of: tempoPercent) { _, value in settings.tempoPercent = value }
            Stepper(appString("Count-in: \(countInSeconds) seconds"), value: $countInSeconds, in: MusicSettings.countInSecondsRange)
                .onChange(of: countInSeconds) { _, value in settings.countInSeconds = value }
            Toggle(appString("Wait for me: the music waits for the right note"), isOn: $waitForMe)
                .onChange(of: waitForMe) { _, value in settings.waitForMe = value }

            Picker(appString("Hints in Learn to Write"), selection: $hintLevel) {
                ForEach(WriteHintLevel.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .frame(maxWidth: 420)
            .onChange(of: hintLevel) { _, value in settings.hintLevel = value }

            Toggle(appString("Suggest tuning first when the Music window opens"), isOn: $promptsToTune)
                .onChange(of: promptsToTune) { _, value in settings.promptsToTuneFirst = value }

            Divider()
            Toggle(appString("Allow automatic transcription"), isOn: $allowsTranscription)
                .onChange(of: allowsTranscription) { _, value in settings.allowsAutomaticTranscription = value }
            Text(appString("Lets the Music window turn a recording into notes. It is done on this Mac, it is a best guess, and you check the result before using it."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }
}
