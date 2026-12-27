import SwiftUI

/// Play Along: the score with blue and red noteheads as she plays, practice controls on top, and the
/// small Pitch Meter on the right.
struct PlayAlongView: View {
    let score: MusicScore
    @State private var session: PlayAlongSession
    @State private var settings = MusicSettings().playAlongSettings
    @State private var instrument = MusicSettings().defaultInstrument
    @State private var isLooping = false
    @State private var loopStart = 1
    @State private var loopEnd = 4

    init(score: MusicScore, source: AudioSampleSource = MicrophoneCapture()) {
        self.score = score
        let listening = MusicListeningSession(source: source, tuning: .playAlong)
        listening.choice = MusicSettings().defaultInstrument
        let run = PlayAlongSession(timeline: ScorePlaybackBuilder.build(score: score), listening: listening)
        let clicker = CountInClickPlayer()
        run.playClick = { isAccent in clicker.click(isAccent: isAccent) }
        _session = State(initialValue: run)
    }

    private var isRunning: Bool { session.phase == .countIn || session.phase == .playing }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 8) {
                controls
                ScoreSheetView(
                    score: score, noteHighlights: session.noteHighlights, ghostNotes: session.ghostPlacements, cursor: session.cursor
                )
            }
            Divider()
            PitchMeterView(display: session.listening.meterDisplay)
        }
        .sheet(isPresented: Binding(get: { session.phase == .finished && session.summary != nil }, set: { _ in })) {
            if let summary = session.summary {
                PlayAlongSummaryView(summary: summary) { session.stop() }
            }
        }
        .onDisappear { session.stop() }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            HStack {
                Button(isRunning ? appString("Stop") : appString("Listen")) {
                    if isRunning { session.stop() } else { start() }
                }
                .keyboardShortcut(.space, modifiers: [])
                if session.phase == .countIn {
                    Text(appString("Get ready: \(Int(session.countInRemaining.rounded(.up)))")).foregroundStyle(.secondary)
                }
                Spacer()
                Picker(appString("Instrument"), selection: $instrument) {
                    Text(InstrumentChoice.piano.displayName).tag(InstrumentChoice.piano)
                    Text(InstrumentChoice.clarinet.displayName).tag(InstrumentChoice.clarinet)
                }
                .pickerStyle(.segmented).frame(width: 220).disabled(isRunning)
            }
            HStack {
                Text(appString("Tempo \(Int((settings.tempoScale * 100).rounded()))%"))
                Slider(value: $settings.tempoScale, in: 0.5...1).frame(width: 140)
                if instrument == .piano {
                    Picker(appString("Hands"), selection: $settings.staff) {
                        Text(appString("Both hands")).tag(PlayAlongStaffChoice.all)
                        Text(appString("Right hand")).tag(PlayAlongStaffChoice.staff(1))
                        Text(appString("Left hand")).tag(PlayAlongStaffChoice.staff(2))
                    }
                    .frame(width: 170)
                }
                Toggle(appString("Wait for me"), isOn: $settings.waitForMe)
                Toggle(appString("Loop"), isOn: $isLooping)
                if isLooping {
                    Stepper(appString("From bar \(loopStart)"), value: $loopStart, in: 1...max(1, score.measureCount))
                    Stepper(appString("to \(loopEnd)"), value: $loopEnd, in: 1...max(1, score.measureCount))
                }
                Spacer()
            }
            .disabled(isRunning)
            .font(.callout)
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private func start() {
        session.listening.choice = instrument
        var run = settings
        run.loopMeasures = isLooping ? (min(loopStart, loopEnd) - 1)...(max(loopStart, loopEnd) - 1) : nil
        session.begin(settings: run)
    }
}

/// The end of a run: how it went and which bars to try again.
struct PlayAlongSummaryView: View {
    let summary: PlayAlongSummary
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Text(appString("\(Int((summary.accuracy * 100).rounded()))% of notes right")).font(.title2.weight(.semibold))
            Text(appString("\(summary.hitNotes) of \(summary.totalNotes) notes on time and in tune"))
            if summary.lateNotes + summary.earlyNotes > 0 { Text(appString("\(summary.lateNotes + summary.earlyNotes) notes were late or early")) }
            if summary.wrongNotes > 0 { Text(appString("\(summary.wrongNotes) notes were a different pitch")) }
            if summary.missedNotes > 0 { Text(appString("\(summary.missedNotes) notes were not heard")) }
            if !summary.measuresToRetry.isEmpty {
                let bars = summary.measuresToRetry.map { String($0 + 1) }.joined(separator: ", ")
                Text(appString("Try these bars again: \(bars)")).multilineTextAlignment(.center)
            }
            Button(appString("Done")) { onDone(); dismiss() }.keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(minWidth: 320)
    }
}

#Preview("Play Along") {
    PlayAlongPreview().frame(width: 900, height: 600)
}

private struct PlayAlongPreview: View {
    @State private var score: MusicScore?

    var body: some View {
        Group {
            if let score { PlayAlongView(score: score) } else { ProgressView() }
        }
        .task {
            guard let sample = BundledSampleScores.all.first else { return }
            score = try? await BundledSampleScores.load(sample)
        }
    }
}
