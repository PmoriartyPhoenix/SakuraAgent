import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Compose: write your own piece by dragging notes and marks from the gallery onto the staff. Tap a note to pick it, then use
/// "Marks" (or right-click an item in the gallery to choose its option) to add, change or remove what is on it.
struct ComposeView: View {
    @State private var session: ComposeSession
    @State private var title = ""
    @State private var pendingInstrument: InstrumentChoice?
    @State private var message: String?

    init(instrument: InstrumentChoice = .piano) {
        _session = State(initialValue: ComposeSession(instrument: instrument))
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                gallery.frame(width: 250)
                Divider()
                VStack(spacing: 0) {
                    if !session.outOfRangeNotes.isEmpty { rangeBanner }
                    ScoreSheetView(
                        score: session.score, noteHighlights: session.noteHighlights,
                        onNoteTapped: { session.selectedNote = $0 },
                        onPlacementTap: { _ = session.place(at: $0) },
                        onPlacementDrop: { text, target in session.drop(text, at: target) },
                        previewText: { session.previewName(at: $0) }
                    )
                    Divider()
                    inspector
                }
            }
        }
        .onDisappear { session.stopPlaying() }
        .confirmationDialog(
            appString("Start a new piece?"), isPresented: Binding(get: { pendingInstrument != nil }, set: { if !$0 { pendingInstrument = nil } }),
            titleVisibility: .visible
        ) {
            Button(appString("Start a new piece"), role: .destructive) {
                if let pendingInstrument { session.startNewPiece(for: pendingInstrument) }
                pendingInstrument = nil
            }
            Button(appString("Cancel"), role: .cancel) { pendingInstrument = nil }
        } message: {
            Text(appString("Changing the instrument changes the staves, so this piece is cleared. Save it first if you want to keep it."))
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack {
            TextField(appString("Title"), text: $title).frame(width: 160)
                .onChange(of: title) { _, value in session.setTitle(value) }
            Picker(appString("Instrument"), selection: Binding(
                get: { session.instrument },
                set: { choice in
                    if session.hasNotes { pendingInstrument = choice } else { session.startNewPiece(for: choice) }
                }
            )) {
                Text(InstrumentChoice.piano.displayName).tag(InstrumentChoice.piano)
                Text(InstrumentChoice.clarinet.displayName).tag(InstrumentChoice.clarinet)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            Spacer()
            Button(appString("Undo")) { session.undo() }.disabled(!session.editor.canUndo).keyboardShortcut("z")
            Button(appString("Redo")) { session.redo() }.disabled(!session.editor.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
            Button(appString("Add measure")) { session.addMeasure() }
            Button(session.player.isPlaying ? appString("Stop") : appString("Play")) {
                if session.player.isPlaying { session.stopPlaying() } else { session.play() }
            }
            Button(appString("Save")) {
                message = session.save(named: title.isEmpty ? appString("My piece") : title) ? appString("Saved.") : appString("Could not save.")
            }
            Menu(appString("Export")) {
                Button(appString("MusicXML…")) { export(data: Data(session.musicXML.utf8), type: "musicxml") }
                Button(appString("MIDI…")) { export(data: session.midiData, type: "mid") }
            }
            .fixedSize()
        }
        .padding(8)
    }

    private var rangeBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(appString("\(session.outOfRangeNotes.count) notes are outside what this instrument can play. They are marked in red and have not been moved."))
                .font(.callout)
            Spacer()
        }
        .padding(6)
        .background(.orange.opacity(0.12))
    }

    // MARK: Gallery

    private var gallery: some View {
        List {
            ForEach(session.galleryCategories, id: \.category) { group in
                Section(group.category.title) {
                    ForEach(group.items) { item in galleryRow(item) }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func galleryRow(_ item: ComposeGalleryItem) -> some View {
        let isSelected = item.piece != nil && item.piece == session.selectedPiece
        return HStack {
            Group {
                if item.glyphs.isEmpty { Text(item.symbol).font(.system(size: 16)) } else { MusicGlyphIcon(codepoints: item.glyphs) }
            }
            .frame(width: 40, height: 28)
            VStack(alignment: .leading) {
                Text(item.title).lineLimit(2)
                if let options = item.options {
                    let current = session.chosenOptions[item.id] ?? options.defaultChoiceID
                    Text(options.choices.first { $0.id == current }?.title ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
        .background(isSelected ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .draggable(item.payload)
        .onTapGesture {
            if let piece = item.piece { session.selectedPiece = piece } else if item.target == .note { session.applyToSelection(item) }
        }
        // Right-click (or Control-click) chooses the option the item uses when dropped; the same list is in the Marks menu.
        .contextMenu {
            if let options = item.options {
                ForEach(options.choices) { choice in
                    Button(choice.title) { session.chooseOption(choice.id, for: item) }
                }
            }
        }
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(selectedNoteDescription).font(.callout)
                Menu(appString("Marks")) { marksMenu }.fixedSize().disabled(session.selectedNote == nil)
                Menu(appString("Remove a mark")) { removeMenu }.fixedSize().disabled(session.selectedNote == nil)
                Button(appString("Delete note")) { session.removeSelectedNote() }.disabled(session.selectedNote == nil)
                Picker(appString("Accidental"), selection: $session.accidental) {
                    Text(appString("By key")).tag(Int?.none)
                    Text("♯").tag(Int?.some(1))
                    Text("♭").tag(Int?.some(-1))
                    Text("♮").tag(Int?.some(0))
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 190)
                Spacer()
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            if let error = session.lastError {
                Text(errorText(error)).font(.callout).foregroundStyle(.red)
            }
            if !session.spans.isEmpty { spanList }
        }
        .padding(8)
    }

    private var selectedNoteDescription: String {
        guard let id = session.selectedNote, let note = session.score.parts[0].measures[safe: id.measureIndex]?.notes[safe: id.noteIndex],
              let pitch = note.pitch else { return appString("Tap a note to add marks to it.") }
        return appString("\(pitch.displayName) in measure \(id.measureIndex + 1)")
    }

    /// Items that go on a note, each with its option choices (only the valid ones).
    @ViewBuilder
    private var marksMenu: some View {
        ForEach(session.galleryCategories.flatMap(\.items).filter { $0.target == .note }) { item in
            if item.options == nil {
                Button(item.title) { session.applyToSelection(item) }
            } else {
                Menu(item.title) {
                    ForEach(session.choices(for: item)) { choice in
                        Button(choice.title) { session.applyToSelection(item, choice: choice.id) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var removeMenu: some View {
        ForEach(session.galleryCategories.flatMap(\.items).filter { $0.target == .note && $0.id != "accidental" }) { item in
            Button(item.title) { session.removeFromSelection(item) }
        }
    }

    /// Marks that last: each has a length in beats that can be changed with the buttons (and by VoiceOver).
    private var spanList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(appString("Marks that last")).font(.caption.bold())
            ForEach(Array(session.spans.enumerated()), id: \.offset) { _, span in
                HStack {
                    Text(name(of: span)).frame(width: 150, alignment: .leading)
                    Text(appString("Measure \(span.start.measure + 1) to measure \(span.end.measure + 1)"))
                    Button("−") { session.resize(span, byBeats: -1) }.accessibilityLabel(appString("Shorter by one beat"))
                    Button("+") { session.resize(span, byBeats: 1) }.accessibilityLabel(appString("Longer by one beat"))
                    Button(appString("Remove")) { session.remove(span) }
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func name(of span: ComposeSpan) -> String {
        switch span.family {
        case .hairpin(let isCrescendo): return isCrescendo ? appString("Crescendo") : appString("Diminuendo")
        case .octaveShift(let label, _): return label
        case .pedal: return appString("Pedal")
        }
    }

    private func errorText(_ error: ScoreEditError) -> String {
        switch error {
        case .doesNotFit: return appString("That does not fit in the measure. Try a shorter note, an earlier spot, or another choice.")
        case .noSuchMeasure: return appString("Pick a spot on the staff.")
        case .noSuchNote: return appString("Pick a note first. This mark goes on a note.")
        case .notAFinePlace: return appString("That is not possible there.")
        }
    }

    private func export(data: Data, type: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ((title.isEmpty ? appString("My piece") : title) as NSString).appendingPathExtension(type) ?? "piece"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        message = (try? data.write(to: url, options: .atomic)) != nil ? appString("Exported.") : appString("Could not export.")
    }
}

#Preview("Compose") {
    ComposeView().frame(width: 1100, height: 700)
}
