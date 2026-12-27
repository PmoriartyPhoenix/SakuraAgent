import SwiftUI

/// Learn to Write: a blank staff she fills in herself. Pieces come from a palette (dragged or picked
/// and tapped), the hint strip says what she is playing, and Check compares her take with the page.
struct LearnToWriteView: View {
    @State private var session: LearnToWriteSession
    @State private var instrument = MusicSettings().defaultInstrument
    @State private var isGrandStaff = false
    @State private var title = ""
    @State private var showsOpenList = false
    @State private var saveMessage: String?

    init(source: AudioSampleSource = MicrophoneCapture()) {
        let listening = MusicListeningSession(source: source, tuning: .playAlong)
        listening.choice = MusicSettings().defaultInstrument
        let writing = LearnToWriteSession(listening: listening)
        writing.hintLevel = MusicSettings().hintLevel
        _session = State(initialValue: writing)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            palette
            Divider()
            ScoreSheetView(
                score: session.score, noteHighlights: session.noteHighlights,
                onNoteTapped: { session.remove($0) },
                onPlacementTap: { session.place(at: $0) },
                onPlacementDrop: { text, target in
                    guard let piece = WritablePiece(payload: text) else { return false }
                    session.selectedPiece = piece
                    return session.place(at: target) != nil
                },
                previewText: { session.previewName(at: $0) }
            )
            Divider()
            feedback
        }
        .onDisappear { session.stopListening(); session.stopPlaying() }
        .sheet(isPresented: $showsOpenList) { openList }
    }

    // MARK: Pieces

    private var toolbar: some View {
        HStack {
            TextField(appString("Title"), text: $title).frame(width: 160)
            Picker(appString("Instrument"), selection: $instrument) {
                Text(InstrumentChoice.piano.displayName).tag(InstrumentChoice.piano)
                Text(InstrumentChoice.clarinet.displayName).tag(InstrumentChoice.clarinet)
            }
            .pickerStyle(.segmented).frame(width: 220)
            .onChange(of: instrument) { _, choice in
                session.listening.choice = choice
                isGrandStaff = choice == .piano
                session.restart(grandStaff: isGrandStaff, transposeSemitones: choice == .clarinet ? -2 : 0)
            }
            if !isGrandStaff {
                Picker(appString("Clef"), selection: Binding(get: { session.clef }, set: { session.setClef($0) })) {
                    Text(appString("Treble")).tag(MusicClef.treble)
                    Text(appString("Bass")).tag(MusicClef.bass)
                }
                .frame(width: 130)
            }
            Spacer()
            Button(appString("Undo")) { session.undo() }.disabled(!session.editor.canUndo).keyboardShortcut("z")
            Button(appString("Redo")) { session.redo() }.disabled(!session.editor.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
            Button(appString("Add measure")) { session.addMeasure() }
            Button(session.player.isPlaying ? appString("Stop") : appString("Play")) {
                if session.player.isPlaying { session.stopPlaying() } else { session.play() }
            }
            Button(appString("Save")) {
                saveMessage = session.save(named: title.isEmpty ? appString("My piece") : title)
                    ? appString("Saved.") : appString("Could not save.")
            }
            Button(appString("Open")) { showsOpenList = true }
        }
        .padding(8)
    }

    private var palette: some View {
        VStack(spacing: 6) {
            HStack {
                ForEach(paletteTypes, id: \.rawValue) { type in
                    paletteButton(.note(type, dots: 0), symbol: noteSymbol(type))
                }
                Divider().frame(height: 22)
                ForEach(paletteTypes.prefix(4), id: \.rawValue) { type in
                    paletteButton(.rest(type, dots: 0), symbol: restSymbol(type))
                }
                Divider().frame(height: 22)
                Toggle(appString("Dotted"), isOn: Binding(
                    get: { session.selectedPiece.dots > 0 },
                    set: { session.selectedPiece = session.selectedPiece.isRest ? .rest(session.selectedPiece.noteType, dots: $0 ? 1 : 0) : .note(session.selectedPiece.noteType, dots: $0 ? 1 : 0) }
                ))
                Picker(appString("Accidental"), selection: $session.accidental) {
                    Text(appString("By key")).tag(Int?.none)
                    Text("♯").tag(Int?.some(1))
                    Text("♭").tag(Int?.some(-1))
                    Text("♮").tag(Int?.some(0))
                }
                .pickerStyle(.segmented).frame(width: 190)
                Spacer()
            }
            if let error = session.lastError {
                Text(message(for: error)).font(.callout).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(8)
    }

    private let paletteTypes: [MusicNoteType] = [.whole, .half, .quarter, .eighth, .sixteenth]

    private func paletteButton(_ base: WritablePiece, symbol: String) -> some View {
        let dots = session.selectedPiece.dots
        let piece: WritablePiece = base.isRest ? .rest(base.noteType, dots: dots) : .note(base.noteType, dots: dots)
        let isSelected = session.selectedPiece.noteType == piece.noteType && session.selectedPiece.isRest == piece.isRest
        return Text(symbol).font(.system(size: 22))
            .frame(width: 38, height: 32)
            .background(isSelected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            .draggable(piece.payload)
            .onTapGesture { session.selectedPiece = piece }
            .accessibilityLabel(accessibilityName(for: piece))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func noteSymbol(_ type: MusicNoteType) -> String {
        switch type {
        case .whole: return "𝅝"
        case .half: return "𝅗𝅥"
        case .quarter: return "♩"
        case .eighth: return "♪"
        default: return "𝅘𝅥𝅯"
        }
    }

    private func restSymbol(_ type: MusicNoteType) -> String {
        switch type {
        case .whole: return "𝄻"
        case .half: return "𝄼"
        case .quarter: return "𝄽"
        default: return "𝄾"
        }
    }

    private func accessibilityName(for piece: WritablePiece) -> String {
        let kind = piece.isRest ? appString("rest") : appString("note")
        return "\(piece.noteType.rawValue) \(kind)"
    }

    private func message(for error: ScoreEditError) -> String {
        switch error {
        case .doesNotFit: return appString("That does not fit in the measure. Try a shorter note or an earlier spot.")
        case .noSuchMeasure, .noSuchNote: return appString("Pick a spot on the staff.")
        case .notAFinePlace: return appString("That note is already there.")
        }
    }

    // MARK: Listening and feedback

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(session.isRecordingTake ? appString("Stop and check") : appString("Play to check")) {
                    if session.isRecordingTake { session.endTake() } else { session.startTake() }
                }
                Picker(appString("Hints"), selection: $session.hintLevel) {
                    ForEach(WriteHintLevel.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .frame(width: 280)
                Toggle(appString("Check"), isOn: $session.isCheckEnabled)
                Spacer()
                if let saveMessage { Text(saveMessage).foregroundStyle(.secondary) }
            }
            Text(session.hintText ?? appString("Play a note and I will tell you what I hear."))
                .foregroundStyle(.secondary)
                .accessibilityLabel(appString("Hint"))
            if let nudge = session.clefNudge { Text(nudge).foregroundStyle(.orange) }
            if !session.checkItems.isEmpty {
                Text(WriteChecker.summary(of: session.checkItems)).font(.callout.weight(.semibold))
                ForEach(Array(session.checkSentences.enumerated()), id: \.offset) { _, sentence in Text(sentence).font(.callout) }
            }
        }
        .padding(8)
    }

    private var openList: some View {
        VStack(alignment: .leading) {
            Text(appString("Open a piece")).font(.headline)
            List(session.savedPieces(), id: \.self) { url in
                Button(url.deletingPathExtension().lastPathComponent) {
                    if session.open(url) { title = url.deletingPathExtension().lastPathComponent }
                    showsOpenList = false
                }
            }
            Button(appString("Cancel")) { showsOpenList = false }
        }
        .padding()
        .frame(width: 320, height: 300)
    }
}

#Preview("Learn to Write") {
    LearnToWriteView().frame(width: 900, height: 600)
}
