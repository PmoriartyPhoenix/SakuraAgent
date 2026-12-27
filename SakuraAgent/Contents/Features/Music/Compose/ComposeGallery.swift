import Foundation

/// One choice in an option menu (a dynamic level, a time signature, a length).
nonisolated struct NotationChoice: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
}

/// The choices a gallery item offers, as data, so the gallery and the right-click menus come from one list.
nonisolated struct NotationOptionSet: Equatable, Sendable {
    let title: String
    let choices: [NotationChoice]
    /// What a plain drop uses; the menu changes it afterwards.
    let defaultChoiceID: String
}

/// Where in the gallery an item is shown.
nonisolated enum ComposeCategory: String, CaseIterable, Identifiable, Sendable {
    case notes, rests, accidentals, articulations, ornaments, dynamics, spans, connections, signatures, repeats, words, instrumentSpecific

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notes: return appString("Notes")
        case .rests: return appString("Rests")
        case .accidentals: return appString("Accidentals")
        case .articulations: return appString("Articulations")
        case .ornaments: return appString("Ornaments")
        case .dynamics: return appString("Dynamics")
        case .spans: return appString("Marks that last")
        case .connections: return appString("Ties and slurs")
        case .signatures: return appString("Key, time and clef")
        case .repeats: return appString("Repeats and barlines")
        case .words: return appString("Words and tempo")
        case .instrumentSpecific: return appString("For this instrument")
        }
    }
}

/// What a gallery item is put on.
nonisolated enum ComposeTargetKind: Equatable, Sendable {
    /// Put on the staff as a new note or rest (drag onto a line or space).
    case staffSpot
    /// Attaches to a note that is already placed.
    case note
    /// Sits at a place in the music (a dynamic, words).
    case position
    /// Applies to a measure (a time signature, a repeat).
    case measure
    case piece
}

nonisolated struct ComposeGalleryItem: Identifiable, Equatable, Sendable {
    /// For example "articulation.staccato". Notes and rests use the staff-writing ids "note.quarter" and "rest.quarter".
    let id: String
    let title: String
    /// A short sign for the gallery button, used when there is no music-font glyph.
    let symbol: String
    /// The music-font (SMuFL) glyphs that draw the item's picture, side by side.
    var glyphs: [UInt32] = []
    let category: ComposeCategory
    let target: ComposeTargetKind
    /// Which instruments see it; nil means all.
    let instruments: Set<InstrumentProfile.Kind>?
    let options: NotationOptionSet?
    /// The note or rest a drag carries (`WritablePiece` text), for the staff-spot items.
    var piece: WritablePiece?

    /// The text a drag carries: the piece for notes and rests, otherwise a mark id.
    var payload: String { piece?.payload ?? "mark:\(id)" }
}

/// A place a gallery item is applied: found from a note tapped, or from where something was dropped.
nonisolated struct ComposeTarget: Equatable, Sendable {
    let measure: Int
    let staff: Int
    let division: Int
    /// The note at that place, if there is one.
    let note: ScoreNoteID?

    var position: ScorePosition { ScorePosition(measure: measure, division: division) }
}

/// The gallery for each instrument and what applying an item does. Nothing here writes notes: it only changes what she placed.
nonisolated enum ComposeGallery {
    static let markPrefix = "mark:"

    private static let beatLengths = [
        NotationChoice(id: "4", title: appString("1 beat")), NotationChoice(id: "8", title: appString("2 beats")),
        NotationChoice(id: "16", title: appString("1 measure (4 beats)")), NotationChoice(id: "32", title: appString("2 measures"))
    ]

    private static func item(
        _ id: String, _ title: String, _ symbol: String, _ category: ComposeCategory, on target: ComposeTargetKind,
        for instruments: Set<InstrumentProfile.Kind>? = nil, options: NotationOptionSet? = nil, glyphs: [UInt32] = []
    ) -> ComposeGalleryItem {
        ComposeGalleryItem(id: id, title: title, symbol: symbol, glyphs: glyphs, category: category, target: target, instruments: instruments, options: options)
    }

    private static func lengthOptions(default defaultID: String) -> NotationOptionSet {
        NotationOptionSet(title: appString("Length"), choices: beatLengths, defaultChoiceID: defaultID)
    }

    private static let majorKeyNames = ["C♭", "G♭", "D♭", "A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯"]
    private static let minorKeyNames = ["A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯", "G♯", "D♯", "A♯"]

    private static var keyChoices: [NotationChoice] {
        (-7...7).map { NotationChoice(id: "M\($0)", title: appString("\(majorKeyNames[$0 + 7]) major")) } +
            (-7...7).map { NotationChoice(id: "m\($0)", title: appString("\(minorKeyNames[$0 + 7]) minor")) }
    }

    /// Time signatures offered: ids are "beats/unit" or "cut".
    private static let timeChoices: [NotationChoice] = [
        NotationChoice(id: "2/4", title: "2/4"), NotationChoice(id: "3/4", title: "3/4"), NotationChoice(id: "4/4", title: "4/4"),
        NotationChoice(id: "5/4", title: "5/4"), NotationChoice(id: "6/8", title: "6/8"), NotationChoice(id: "7/8", title: "7/8"),
        NotationChoice(id: "12/8", title: "12/8"), NotationChoice(id: "cut", title: appString("Cut time (2/2)"))
    ]

    /// Every item, for every instrument.
    static var allItems: [ComposeGalleryItem] {
        var items: [ComposeGalleryItem] = []
        // Note type, names (plain, dotted, rest), the sign for the note and for the rest.
        let shapes: [(MusicNoteType, String, String, String, UInt32, UInt32)] = [
            (.whole, appString("Whole note"), appString("Dotted whole note"), appString("Whole rest"), 0xE1D2, SMuFL.restWhole),
            (.half, appString("Half note"), appString("Dotted half note"), appString("Half rest"), 0xE1D3, SMuFL.restHalf),
            (.quarter, appString("Quarter note"), appString("Dotted quarter note"), appString("Quarter rest"), 0xE1D5, SMuFL.restQuarter),
            (.eighth, appString("Eighth note"), appString("Dotted eighth note"), appString("Eighth rest"), 0xE1D7, SMuFL.rest8th),
            (.sixteenth, appString("Sixteenth note"), appString("Dotted sixteenth note"), appString("Sixteenth rest"), 0xE1D9, SMuFL.rest16th)
        ]
        for shape in shapes {
            var note = item("note.\(shape.0.rawValue)", shape.1, "", .notes, on: .staffSpot, glyphs: [shape.4])
            note.piece = .note(shape.0, dots: 0)
            var dotted = item("note.\(shape.0.rawValue).dotted", shape.2, "", .notes, on: .staffSpot, glyphs: [shape.4, 0xE1FC])
            dotted.piece = .note(shape.0, dots: 1)
            var rest = item("rest.\(shape.0.rawValue)", shape.3, "", .rests, on: .staffSpot, glyphs: [shape.5])
            rest.piece = .rest(shape.0, dots: 0)
            items += [note, dotted, rest]
        }
        items.append(item("accidental", appString("Sharp, flat or natural"), "♯", .accidentals, on: .note, options: NotationOptionSet(
            title: appString("Accidental"),
            choices: [NotationChoice(id: "1", title: appString("Sharp")), NotationChoice(id: "-1", title: appString("Flat")), NotationChoice(id: "0", title: appString("Natural"))],
            defaultChoiceID: "1"
        )))
        items += [
            item("articulation.staccato", appString("Staccato"), "·", .articulations, on: .note),
            item("articulation.accent", appString("Accent"), ">", .articulations, on: .note),
            item("articulation.tenuto", appString("Tenuto"), "–", .articulations, on: .note),
            item("articulation.marcato", appString("Marcato"), "^", .articulations, on: .note),
            item("ornament.trill", appString("Trill"), "tr", .ornaments, on: .note),
            item("ornament.mordent", appString("Mordent"), "𝆘", .ornaments, on: .note, options: NotationOptionSet(
                title: appString("Kind"),
                choices: [NotationChoice(id: "mordent", title: appString("Mordent (note below)")), NotationChoice(id: "inverted", title: appString("Short trill (note above)"))],
                defaultChoiceID: "mordent"
            )),
            item("ornament.turn", appString("Turn"), "∾", .ornaments, on: .note),
            item("ornament.fermata", appString("Fermata (hold)"), "𝄐", .ornaments, on: .note),
            item("dynamic", appString("Loudness"), "mf", .dynamics, on: .position, options: NotationOptionSet(
                title: appString("Level"), choices: ComposeEdits.dynamics.map { NotationChoice(id: $0, title: $0) }, defaultChoiceID: "mf"
            )),
            item("hairpin.crescendo", appString("Crescendo (getting louder)"), "<", .spans, on: .note, options: lengthOptions(default: "8")),
            item("hairpin.diminuendo", appString("Diminuendo (getting softer)"), ">", .spans, on: .note, options: lengthOptions(default: "8")),
            item("tie", appString("Tie"), "⁀", .connections, on: .note),
            item("slur", appString("Slur"), "⌒", .connections, on: .note, options: NotationOptionSet(
                title: appString("Notes under the slur"),
                choices: [2, 3, 4, 5, 6, 8].map { NotationChoice(id: String($0), title: appString("\($0) notes")) }, defaultChoiceID: "4"
            )),
            item("timeSignature", appString("Time signature"), "4/4", .signatures, on: .measure, options: NotationOptionSet(title: appString("Time signature"), choices: timeChoices, defaultChoiceID: "3/4")),
            item("keySignature", appString("Key signature"), "♯♭", .signatures, on: .measure, options: NotationOptionSet(title: appString("Key"), choices: keyChoices, defaultChoiceID: "M0")),
            item("clef", appString("Clef"), "𝄞", .signatures, on: .measure, options: NotationOptionSet(
                title: appString("Clef"), choices: [NotationChoice(id: "treble", title: appString("Treble")), NotationChoice(id: "bass", title: appString("Bass"))], defaultChoiceID: "treble"
            )),
            item("repeat.start", appString("Repeat start"), "𝄆", .repeats, on: .measure),
            item("repeat.end", appString("Repeat end"), "𝄇", .repeats, on: .measure, options: NotationOptionSet(
                title: appString("Times played"), choices: [2, 3, 4].map { NotationChoice(id: String($0), title: appString("\($0) times")) }, defaultChoiceID: "2"
            )),
            item("ending", appString("First or second ending"), "1.", .repeats, on: .measure, options: NotationOptionSet(
                title: appString("Ending"), choices: [NotationChoice(id: "1", title: appString("First ending")), NotationChoice(id: "2", title: appString("Second ending"))], defaultChoiceID: "1"
            )),
            item("barline", appString("Barline"), "‖", .repeats, on: .measure, options: NotationOptionSet(
                title: appString("Barline"),
                choices: [NotationChoice(id: "regular", title: appString("Single")), NotationChoice(id: "double", title: appString("Double")), NotationChoice(id: "final", title: appString("Final"))],
                defaultChoiceID: "double"
            )),
            item("words", appString("Words and tempo"), "Allegro", .words, on: .position, options: NotationOptionSet(
                title: appString("Words"),
                choices: ["Allegro", "Moderato", "Andante", "Adagio", "Presto", "rit.", "a tempo", "dolce", "cresc.", "dim."].map { NotationChoice(id: $0, title: $0) },
                defaultChoiceID: "Andante"
            )),
            item("tempo", appString("Beats per minute"), "♩=", .words, on: .piece, options: NotationOptionSet(
                title: appString("Tempo"), choices: [60, 72, 88, 100, 120, 144].map { NotationChoice(id: String($0), title: "\($0)") }, defaultChoiceID: "100"
            ))
        ]
        // Piano only.
        let piano: Set<InstrumentProfile.Kind> = [.piano]
        items += [
            item("pedal", appString("Pedal"), "𝆮", .instrumentSpecific, on: .note, for: piano, options: lengthOptions(default: "16")),
            item("octave.8va", appString("8va (an octave higher)"), "8va", .instrumentSpecific, on: .note, for: piano, options: lengthOptions(default: "16")),
            item("octave.8vb", appString("8vb (an octave lower)"), "8vb", .instrumentSpecific, on: .note, for: piano, options: lengthOptions(default: "16")),
            item("arpeggio", appString("Rolled chord"), "𝆯", .instrumentSpecific, on: .note, for: piano),
            item("fingering", appString("Finger number"), "3", .instrumentSpecific, on: .note, for: piano, options: NotationOptionSet(
                title: appString("Finger"), choices: (1...5).map { NotationChoice(id: String($0), title: String($0)) }, defaultChoiceID: "1"
            )),
            item("tremolo", appString("Tremolo"), "𝆖", .instrumentSpecific, on: .note, for: piano, options: NotationOptionSet(
                title: appString("Slashes"), choices: (1...3).map { NotationChoice(id: String($0), title: String($0)) }, defaultChoiceID: "1"
            ))
        ]
        // Clarinet only.
        let clarinet: Set<InstrumentProfile.Kind> = [.bFlatClarinet]
        items += [
            item("articulation.breath", appString("Breath mark"), ",", .instrumentSpecific, on: .note, for: clarinet),
            item("articulation.caesura", appString("Caesura (stop)"), "//", .instrumentSpecific, on: .note, for: clarinet),
            item("glissando", appString("Glissando to the next note"), "↗", .instrumentSpecific, on: .note, for: clarinet),
            item("flutter", appString("Flutter-tongue"), "𝆖", .instrumentSpecific, on: .note, for: clarinet)
        ]
        return items.map { entry in
            var withGlyphs = entry
            if withGlyphs.glyphs.isEmpty, let glyphs = glyphsByItemID[entry.id] { withGlyphs.glyphs = glyphs }
            return withGlyphs
        }
    }

    /// The music-font pictures for items whose sign is not plain text.
    private static let glyphsByItemID: [String: [UInt32]] = [
        "accidental": [SMuFL.accidentalSharp],
        "articulation.staccato": [SMuFL.staccatoAbove], "articulation.accent": [SMuFL.accentAbove],
        "articulation.tenuto": [SMuFL.tenutoAbove], "articulation.marcato": [SMuFL.marcatoAbove],
        "articulation.breath": [SMuFL.breathMarkComma], "articulation.caesura": [SMuFL.caesura],
        "ornament.trill": [SMuFL.ornamentTrill], "ornament.mordent": [SMuFL.ornamentMordent],
        "ornament.turn": [SMuFL.ornamentTurn], "ornament.fermata": [SMuFL.fermataAbove],
        "dynamic": [SMuFL.dynamicCodepoints["mf"] ?? 0xE52D], "clef": [SMuFL.gClef],
        "repeat.start": [0xE040], "repeat.end": [0xE041],
        "pedal": [SMuFL.pedalMark], "arpeggio": [SMuFL.arpeggioSegment],
        "tremolo": [SMuFL.tremoloOne], "flutter": [0xE222]
    ]

    /// The items this instrument shows. A generic instrument shows only what both do.
    static func items(for kind: InstrumentProfile.Kind) -> [ComposeGalleryItem] {
        allItems.filter { $0.instruments?.contains(kind) ?? true }
    }

    static func item(id: String, for kind: InstrumentProfile.Kind) -> ComposeGalleryItem? {
        items(for: kind).first { $0.id == id }
    }

    /// Items grouped for display, in the gallery's order.
    static func categories(for kind: InstrumentProfile.Kind) -> [(category: ComposeCategory, items: [ComposeGalleryItem])] {
        let available = items(for: kind)
        return ComposeCategory.allCases.compactMap { category in
            let inCategory = available.filter { $0.category == category }
            return inCategory.isEmpty ? nil : (category, inCategory)
        }
    }

    /// The id inside a mark drag ("mark:articulation.staccato"), or nil when the text is a note or rest.
    static func markID(fromPayload text: String) -> String? {
        text.hasPrefix(markPrefix) ? String(text.dropFirst(markPrefix.count)) : nil
    }

    // MARK: Which choices are valid right now

    /// The choices that make sense at `target`: no time signature that would cut a note off, no slur longer than the notes there are.
    static func validChoices(for item: ComposeGalleryItem, at target: ComposeTarget, in score: MusicScore) -> [NotationChoice] {
        guard let options = item.options else { return [] }
        switch item.id {
        case "timeSignature":
            return options.choices.filter { choice in
                guard let signature = timeSignature(from: choice.id) else { return false }
                return ComposeEdits.canChangeTimeSignature(beats: signature.beats, unit: signature.unit, fromMeasure: target.measure, in: score)
            }
        case "slur":
            guard let note = target.note else { return [] }
            return options.choices.filter { choice in
                guard let count = Int(choice.id) else { return false }
                return ComposeEdits.nextSoundingNote(after: note, in: score, skipping: count - 2) != nil
            }
        default:
            return options.choices
        }
    }

    static func timeSignature(from id: String) -> (beats: Int, unit: Int, symbol: MusicTimeSymbol)? {
        if id == "cut" { return (2, 2, .cut) }
        let parts = id.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1], .numbers)
    }

    // MARK: Applying

    /// Puts an item on `target` with a choice (or the item's default). Refused changes say why and change nothing.
    @discardableResult
    static func apply(_ item: ComposeGalleryItem, choice: String? = nil, at target: ComposeTarget, in editor: inout ScoreEditor) -> Result<Void, ScoreEditError> {
        let choice = choice ?? item.options?.defaultChoiceID
        func withNote(_ change: @escaping (ScoreNoteID, inout MusicScore) -> ComposeEdits.Outcome) -> Result<Void, ScoreEditError> {
            guard let note = target.note else { return .failure(.noSuchNote) }
            return editor.edit { change(note, &$0) }
        }
        switch item.id {
        case "accidental":
            guard let alter = choice.flatMap({ Int($0) }) else { return .failure(.notAFinePlace) }
            return withNote { ComposeEdits.setAccidental(alter, for: $0, in: &$1) }
        case "articulation.staccato": return withNote { ComposeEdits.setArticulation(.staccato, on: true, for: $0, in: &$1) }
        case "articulation.accent": return withNote { ComposeEdits.setArticulation(.accent, on: true, for: $0, in: &$1) }
        case "articulation.tenuto": return withNote { ComposeEdits.setArticulation(.tenuto, on: true, for: $0, in: &$1) }
        case "articulation.marcato": return withNote { ComposeEdits.setArticulation(.marcato, on: true, for: $0, in: &$1) }
        case "articulation.breath": return withNote { ComposeEdits.setArticulation(.breathMark, on: true, for: $0, in: &$1) }
        case "articulation.caesura": return withNote { ComposeEdits.setArticulation(.caesura, on: true, for: $0, in: &$1) }
        case "ornament.trill": return withNote { ComposeEdits.setOrnament(.trill, for: $0, in: &$1) }
        case "ornament.mordent": return withNote { ComposeEdits.setOrnament(choice == "inverted" ? .invertedMordent : .mordent, for: $0, in: &$1) }
        case "ornament.turn": return withNote { ComposeEdits.setOrnament(.turn, for: $0, in: &$1) }
        case "ornament.fermata": return withNote { ComposeEdits.setOrnament(.fermata, for: $0, in: &$1) }
        case "arpeggio": return withNote { ComposeEdits.setArpeggio(true, for: $0, in: &$1) }
        case "fingering": return withNote { ComposeEdits.setFingering(choice, for: $0, in: &$1) }
        case "tremolo": return withNote { ComposeEdits.setTremolo(slashes: Int(choice ?? "1") ?? 1, for: $0, in: &$1) }
        case "flutter": return withNote { ComposeEdits.setTremolo(slashes: 3, for: $0, in: &$1) }
        case "glissando": return withNote { ComposeEdits.setGlissando(true, for: $0, in: &$1) }
        case "tie": return withNote { ComposeEdits.setTie(true, for: $0, in: &$1) }
        case "slur": return withNote { ComposeEdits.addSlur(noteCount: Int(choice ?? "4") ?? 4, from: $0, in: &$1) }
        case "dynamic":
            return editor.edit { ComposeEdits.setDynamic(choice, at: target.position, staff: target.staff, in: &$0) }
        case "words":
            return editor.edit { ComposeEdits.setWords(choice ?? "", at: target.position, staff: target.staff, in: &$0) }
        case "tempo":
            return editor.edit { ComposeEdits.setTempo(choice.flatMap(Double.init), in: &$0) }
        case "hairpin.crescendo", "hairpin.diminuendo", "pedal", "octave.8va", "octave.8vb":
            let family: SpanFamily
            switch item.id {
            case "hairpin.crescendo": family = .hairpin(isCrescendo: true)
            case "hairpin.diminuendo": family = .hairpin(isCrescendo: false)
            case "pedal": family = .pedal
            case "octave.8va": family = .octaveShift(label: "8va", offset: -1)
            default: family = .octaveShift(label: "8vb", offset: 1)
            }
            let length = Int(choice ?? "8") ?? 8
            return editor.edit { score in
                let end = ComposeEdits.position(target.position, plus: length, in: score)
                return ComposeEdits.addSpan(family, staff: target.staff, from: target.position, to: end, in: &score)
            }
        case "timeSignature":
            guard let signature = choice.flatMap(timeSignature(from:)) else { return .failure(.notAFinePlace) }
            return editor.edit { ComposeEdits.setTimeSignature(beats: signature.beats, unit: signature.unit, symbol: signature.symbol, fromMeasure: target.measure, in: &$0) }
        case "keySignature":
            guard let choice, let fifths = Int(choice.dropFirst()) else { return .failure(.notAFinePlace) }
            return editor.edit { ComposeEdits.setKeySignature(fifths: fifths, isMinor: choice.hasPrefix("m"), fromMeasure: target.measure, in: &$0) }
        case "clef":
            return editor.edit { ComposeEdits.setClef(choice == "bass" ? .bass : .treble, staff: target.staff, fromMeasure: target.measure, in: &$0) }
        case "repeat.start": return editor.edit { ComposeEdits.setRepeatStart(true, measure: target.measure, in: &$0) }
        case "repeat.end": return editor.edit { ComposeEdits.setRepeatEnd(true, playCount: Int(choice ?? "2") ?? 2, measure: target.measure, in: &$0) }
        case "ending": return editor.edit { ComposeEdits.setEnding([Int(choice ?? "1") ?? 1], measure: target.measure, in: &$0) }
        case "barline":
            let style: MusicBarStyle = choice == "final" ? .final : (choice == "double" ? .double : .regular)
            return editor.edit { ComposeEdits.setBarStyle(style, measure: target.measure, in: &$0) }
        default:
            return .failure(.notAFinePlace)
        }
    }

    /// Takes an item's mark off `target` (the "Remove" in the right-click menu). Time and key signatures stay: change them instead.
    @discardableResult
    static func remove(_ item: ComposeGalleryItem, at target: ComposeTarget, in editor: inout ScoreEditor) -> Result<Void, ScoreEditError> {
        func withNote(_ change: @escaping (ScoreNoteID, inout MusicScore) -> ComposeEdits.Outcome) -> Result<Void, ScoreEditError> {
            guard let note = target.note else { return .failure(.noSuchNote) }
            return editor.edit { change(note, &$0) }
        }
        switch item.id {
        case "articulation.staccato": return withNote { ComposeEdits.setArticulation(.staccato, on: false, for: $0, in: &$1) }
        case "articulation.accent": return withNote { ComposeEdits.setArticulation(.accent, on: false, for: $0, in: &$1) }
        case "articulation.tenuto": return withNote { ComposeEdits.setArticulation(.tenuto, on: false, for: $0, in: &$1) }
        case "articulation.marcato": return withNote { ComposeEdits.setArticulation(.marcato, on: false, for: $0, in: &$1) }
        case "articulation.breath": return withNote { ComposeEdits.setArticulation(.breathMark, on: false, for: $0, in: &$1) }
        case "articulation.caesura": return withNote { ComposeEdits.setArticulation(.caesura, on: false, for: $0, in: &$1) }
        case "ornament.trill", "ornament.mordent", "ornament.turn", "ornament.fermata": return withNote { ComposeEdits.setOrnament(nil, for: $0, in: &$1) }
        case "arpeggio": return withNote { ComposeEdits.setArpeggio(false, for: $0, in: &$1) }
        case "fingering": return withNote { ComposeEdits.setFingering(nil, for: $0, in: &$1) }
        case "tremolo", "flutter": return withNote { ComposeEdits.setTremolo(slashes: 0, for: $0, in: &$1) }
        case "glissando": return withNote { ComposeEdits.setGlissando(false, for: $0, in: &$1) }
        case "tie": return withNote { ComposeEdits.setTie(false, for: $0, in: &$1) }
        case "slur": return withNote { ComposeEdits.removeSlurs(startingAt: $0, in: &$1) }
        case "dynamic": return editor.edit { ComposeEdits.setDynamic(nil, at: target.position, staff: target.staff, in: &$0) }
        case "hairpin.crescendo", "hairpin.diminuendo", "pedal", "octave.8va", "octave.8vb":
            guard let span = span(for: item.id, at: target, in: editor.score) else { return .failure(.noSuchNote) }
            return editor.edit { ComposeEdits.removeSpan(span, in: &$0) }
        case "repeat.start": return editor.edit { ComposeEdits.setRepeatStart(false, measure: target.measure, in: &$0) }
        case "repeat.end": return editor.edit { ComposeEdits.setRepeatEnd(false, measure: target.measure, in: &$0) }
        case "ending": return editor.edit { ComposeEdits.setEnding([], measure: target.measure, in: &$0) }
        case "barline": return editor.edit { ComposeEdits.setBarStyle(.regular, measure: target.measure, in: &$0) }
        default: return .failure(.notAFinePlace)
        }
    }

    /// The span of this item's kind that starts at the target (or covers it on that staff).
    static func span(for itemID: String, at target: ComposeTarget, in score: MusicScore) -> ComposeSpan? {
        ComposeEdits.spans(in: score).first { span in
            guard span.staff == target.staff, span.start <= target.position, target.position < span.end else { return false }
            switch (itemID, span.family) {
            case ("hairpin.crescendo", .hairpin(let isCrescendo)): return isCrescendo
            case ("hairpin.diminuendo", .hairpin(let isCrescendo)): return !isCrescendo
            case ("pedal", .pedal): return true
            case ("octave.8va", .octaveShift(let label, _)): return label == "8va"
            case ("octave.8vb", .octaveShift(let label, _)): return label == "8vb"
            default: return false
            }
        }
    }
}

/// Written notes outside what the instrument can play. They are marked, never moved.
nonisolated enum ComposeRangeChecker {
    /// The notes whose sounding pitch is outside the instrument's range.
    static func outOfRange(in score: MusicScore, profile: InstrumentProfile) -> [ScoreNoteID] {
        var flagged: [ScoreNoteID] = []
        for (partIndex, part) in score.parts.enumerated() {
            for (measureIndex, measure) in part.measures.enumerated() {
                for (noteIndex, note) in measure.notes.enumerated() {
                    guard let pitch = note.pitch else { continue }
                    let sounding = part.soundingMidiNumber(forWritten: pitch) + 12 * note.writtenOctaveOffset
                    if !profile.containsSounding(midi: sounding) { flagged.append(ScoreNoteID(partIndex: partIndex, measureIndex: measureIndex, noteIndex: noteIndex)) }
                }
            }
        }
        return flagged
    }
}
