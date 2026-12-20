import Foundation

/// Reads an uncompressed MusicXML "score-partwise" document into a `MusicScore`.
///
/// It tracks the running position inside each measure (in divisions) so a
/// chord shares one start, `<backup>`/`<forward>` move the position, and the
/// attributes (divisions, time, key, clefs) carry forward from earlier
/// measures. External entities are never resolved (the default for
/// `XMLParser`), so a hostile file cannot pull in other files.
nonisolated final class MusicXMLParserDelegate: NSObject, XMLParserDelegate {
    private(set) var title = ""
    private(set) var composer = ""
    private(set) var parts: [MusicPart] = []
    private(set) var initialTempo: Double?

    // MARK: Document-level state
    private var elementStack: [String] = []
    private var textBuffer = ""
    private var creatorType = ""
    private var movementTitle = ""
    private var partNamesByID: [String: String] = [:]
    private var currentScorePartID = ""

    // MARK: Part state (attributes carry forward measure to measure)
    private var currentPartID = ""
    private var partMeasures: [MusicMeasure] = []
    private var divisionsPerQuarter = 1
    private var beatsPerMeasure = 4
    private var beatUnit = 4
    private var keyFifths = 0
    private var declaredStaffCount = 1
    private var highestStaffUsed = 1
    private var clefsByStaff: [Int: MusicClef] = [1: .treble]
    private var activeEndingNumbers: [Int] = []
    private var endingStopsAfterThisMeasure = false

    // MARK: Measure state
    private var measureNumber = ""
    private var measureNotes: [MusicNote] = []
    private var measurePosition = 0
    private var lastNoteStart = 0
    private var measureStartsRepeat = false
    private var measureEndsRepeat = false
    private var measureRepeatPlayCount = 2
    private var measureTempo: Double?
    private var measureNavigation = MusicNavigationMarks()
    private var measureDirections: [MusicDirection] = []
    private var measureEndBarStyle = MusicBarStyle.regular
    private var measureMultipleRestCount: Int?
    private var measureRepeatSlashes = 0
    private var timeSymbol = MusicTimeSymbol.numbers
    private var keyIsMinor = false
    private var transposeChromatic = 0
    private var transposeOctaveChange = 0
    private var barlineIsOnLeft = false
    private var metronomeUnit = ""
    private var metronomeDots = 0
    private var metronomeText = ""
    /// Written-octave offset in force per staff (set by octave brackets, carried across measures).
    private var octaveOffsetByStaff: [Int: Int] = [:]

    // MARK: Direction state
    private var directionStaff = 1
    private var pendingDirectionKinds: [MusicDirectionKind] = []

    // MARK: Note state
    private var noteStep: MusicPitchStep?
    private var noteAlter = 0
    private var noteOctave: Int?
    private var noteIsRest = false
    private var noteIsChordMember = false
    private var noteIsGrace = false
    private var noteDuration = 0
    private var noteVoice = 1
    private var noteStaff = 1
    private var noteType: MusicNoteType?
    private var noteDotCount = 0
    private var noteTiesToNext = false
    private var noteTiedFromPrevious = false
    private var noteTupletActual: Int?
    private var noteTupletNormal: Int?
    private var noteSlurStartCount = 0
    private var noteSlurStopCount = 0
    private var noteOrnaments: [MusicOrnament] = []
    private var noteArticulations: [MusicArticulation] = []
    private var noteIsArpeggiated = false
    private var noteTremoloSlashes = 0
    private var noteTremoloIsSingle = false
    private var noteFingering: String?
    private var noteGlissandoStarts = false
    private var noteGlissandoStops = false
    private var noteIsSlashedGrace = false
    private var noteIsCue = false
    private var noteNotehead = MusicNoteheadShape.normal
    private var noteTremoloType = ""
    private var noteTwoNoteTremoloSlashes = 0
    private var noteWavyLineStarts = false
    private var noteWavyLineStops = false

    // MARK: Clef state
    private var clefStaffNumber = 1
    private var clefSign = "G"
    private var clefLine = 2

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        elementStack.append(elementName)
        textBuffer = ""

        switch elementName {
        case "creator":
            creatorType = attributeDict["type"] ?? ""
        case "score-part":
            currentScorePartID = attributeDict["id"] ?? ""
        case "part":
            startPart(id: attributeDict["id"] ?? "")
        case "measure":
            startMeasure(number: attributeDict["number"] ?? "")
        case "note":
            resetNoteState()
        case "grace":
            noteIsGrace = true
            noteIsSlashedGrace = attributeDict["slash"] == "yes"
        case "cue":
            noteIsCue = true
        case "time":
            switch attributeDict["symbol"] {
            case "common": timeSymbol = .common
            case "cut": timeSymbol = .cut
            default: timeSymbol = .numbers
            }
        case "key":
            keyIsMinor = false
        case "wavy-line":
            if attributeDict["type"] == "start" { noteWavyLineStarts = true }
            if attributeDict["type"] == "stop" { noteWavyLineStops = true }
        case "measure-repeat":
            if attributeDict["type"] == "start" { measureRepeatSlashes = Int(attributeDict["slashes"] ?? "") ?? 1 }
        case "barline":
            barlineIsOnLeft = attributeDict["location"] == "left"
        case "staccato": if inside("articulations") { noteArticulations.append(.staccato) }
        case "staccatissimo": if inside("articulations") { noteArticulations.append(.staccatissimo) }
        case "accent": if inside("articulations") { noteArticulations.append(.accent) }
        case "tenuto": if inside("articulations") { noteArticulations.append(.tenuto) }
        case "strong-accent": if inside("articulations") { noteArticulations.append(.marcato) }
        case "breath-mark": if inside("articulations") { noteArticulations.append(.breathMark) }
        case "caesura": if inside("articulations") { noteArticulations.append(.caesura) }
        case "arpeggiate":
            noteIsArpeggiated = true
        case "tremolo":
            noteTremoloType = attributeDict["type"] ?? "single"
            noteTremoloIsSingle = noteTremoloType == "single"
        case "glissando":
            if attributeDict["type"] == "start" { noteGlissandoStarts = true }
            if attributeDict["type"] == "stop" { noteGlissandoStops = true }
        case "metronome":
            metronomeUnit = ""
            metronomeDots = 0
            metronomeText = ""
        case "beat-unit-dot":
            metronomeDots += 1
        case "segno":
            if inside("direction-type") { pendingDirectionKinds.append(.segno) }
        case "coda":
            if inside("direction-type") { pendingDirectionKinds.append(.coda) }
        case "chord":
            noteIsChordMember = true
        case "rest":
            noteIsRest = true
        case "dot":
            noteDotCount += 1
        case "tie":
            if attributeDict["type"] == "start" { noteTiesToNext = true }
            if attributeDict["type"] == "stop" { noteTiedFromPrevious = true }
        case "slur":
            if attributeDict["type"] == "start" { noteSlurStartCount += 1 }
            if attributeDict["type"] == "stop" { noteSlurStopCount += 1 }
        case "direction":
            directionStaff = 1
            pendingDirectionKinds = []
        case "trill-mark":
            noteOrnaments.append(.trill)
        case "mordent":
            noteOrnaments.append(.mordent)
        case "inverted-mordent":
            noteOrnaments.append(.invertedMordent)
        case "turn":
            noteOrnaments.append(.turn)
        case "fermata":
            if elementStack.dropLast().last == "notations" { noteOrnaments.append(.fermata) }
        case "pedal":
            switch attributeDict["type"] {
            case "start": pendingDirectionKinds.append(.pedalStart)
            case "change": pendingDirectionKinds.append(.pedalChange)
            case "stop": pendingDirectionKinds.append(.pedalStop)
            default: break
            }
        case "wedge":
            switch attributeDict["type"] {
            case "crescendo": pendingDirectionKinds.append(.wedgeStart(isCrescendo: true))
            case "diminuendo": pendingDirectionKinds.append(.wedgeStart(isCrescendo: false))
            case "stop": pendingDirectionKinds.append(.wedgeStop)
            default: break
            }
        case "octave-shift":
            recordOctaveShift(attributes: attributeDict)
        case "clef":
            clefStaffNumber = Int(attributeDict["number"] ?? "") ?? 1
            clefSign = "G"
            clefLine = 2
        case "repeat":
            if attributeDict["direction"] == "forward" {
                measureStartsRepeat = true
            } else if attributeDict["direction"] == "backward" {
                measureEndsRepeat = true
                measureRepeatPlayCount = Int(attributeDict["times"] ?? "") ?? 2
            }
        case "ending":
            handleEnding(attributes: attributeDict)
        case "sound":
            if let tempoText = attributeDict["tempo"], let tempo = Double(tempoText), tempo > 0 {
                if measureTempo == nil { measureTempo = tempo }
                if initialTempo == nil { initialTempo = tempo }
            }
            recordNavigationMarks(from: attributeDict)
        default:
            // A child of <dynamics> is the dynamic itself ("p", "mf", "sfz", ...).
            if elementStack.dropLast().last == "dynamics", elementName != "other-dynamics" {
                pendingDirectionKinds.append(.dynamic(elementName))
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        textBuffer = ""
        elementStack.removeLast()
        let parentElement = elementStack.last ?? ""

        switch elementName {
        case "work-title":
            if title.isEmpty { title = text }
        case "movement-title":
            movementTitle = text
        case "creator":
            if creatorType == "composer", composer.isEmpty { composer = text }
        case "part-name":
            if parentElement == "score-part" { partNamesByID[currentScorePartID] = text }
        case "divisions":
            if let value = Int(text), value > 0 { divisionsPerQuarter = value }
        case "fifths":
            keyFifths = Int(text) ?? keyFifths
        case "beats":
            // Additive meters such as "3+2" use the sum of the numbers.
            let sum = text.split(separator: "+").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.reduce(0, +)
            if sum > 0 { beatsPerMeasure = sum }
        case "beat-type":
            if let value = Int(text), value > 0 { beatUnit = value }
        case "staves":
            declaredStaffCount = max(1, Int(text) ?? 1)
        case "sign":
            if parentElement == "clef" { clefSign = text }
        case "line":
            if parentElement == "clef" { clefLine = Int(text) ?? clefLine }
        case "clef":
            clefsByStaff[clefStaffNumber] = MusicClef(sign: clefSign, line: clefLine)
        case "step":
            noteStep = MusicPitchStep(rawValue: text)
        case "alter":
            // Microtonal values are rounded to the nearest semitone.
            noteAlter = Int((Double(text) ?? 0).rounded())
        case "octave":
            noteOctave = Int(text)
        case "duration":
            handleDuration(text: text, parentElement: parentElement)
        case "voice":
            if parentElement == "note" { noteVoice = Int(text) ?? 1 }
        case "staff":
            if parentElement == "note" { noteStaff = Int(text) ?? 1 }
            if parentElement == "direction" { directionStaff = Int(text) ?? 1 }
        case "type":
            if parentElement == "note" { noteType = MusicNoteType(rawValue: text) }
        case "actual-notes":
            if parentElement == "time-modification" { noteTupletActual = Int(text) }
        case "normal-notes":
            if parentElement == "time-modification" { noteTupletNormal = Int(text) }
        case "direction":
            finishDirection()
        case "words":
            if parentElement == "direction-type", !text.isEmpty { pendingDirectionKinds.append(.words(text)) }
        case "rehearsal":
            if !text.isEmpty { pendingDirectionKinds.append(.rehearsal(text)) }
        case "beat-unit":
            if parentElement == "metronome" { metronomeUnit = text }
        case "per-minute":
            if parentElement == "metronome" { metronomeText = text }
        case "metronome":
            finishMetronome()
        case "tremolo":
            if noteTremoloIsSingle { noteTremoloSlashes = Int(text) ?? 3 } else { noteTwoNoteTremoloSlashes = Int(text) ?? 3 }
        case "chromatic":
            if parentElement == "transpose" { transposeChromatic = Int(text) ?? 0 }
        case "octave-change":
            if parentElement == "transpose" { transposeOctaveChange = Int(text) ?? 0 }
        case "mode":
            if parentElement == "key" { keyIsMinor = ["minor", "aeolian", "dorian", "phrygian", "locrian"].contains(text) }
        case "multiple-rest":
            measureMultipleRestCount = Int(text)
        case "notehead":
            switch text {
            case "x", "cross": noteNotehead = .x
            case "diamond": noteNotehead = .diamond
            case "triangle", "inverted triangle": noteNotehead = .triangle
            case "slash": noteNotehead = .slash
            default: noteNotehead = .normal
            }
        case "fingering":
            if !text.isEmpty { noteFingering = text }
        case "bar-style":
            if parentElement == "barline", !barlineIsOnLeft {
                switch text {
                case "light-light", "dashed", "dotted": measureEndBarStyle = .double
                case "light-heavy": measureEndBarStyle = .final
                default: break
                }
            }
        case "note":
            finishNote()
        case "measure":
            finishMeasure()
        case "part":
            finishPart()
        default:
            break
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        if title.isEmpty { title = movementTitle }
    }

    // MARK: Parts and measures

    private func startPart(id: String) {
        currentPartID = id
        partMeasures = []
        divisionsPerQuarter = 1
        beatsPerMeasure = 4
        beatUnit = 4
        keyFifths = 0
        declaredStaffCount = 1
        highestStaffUsed = 1
        clefsByStaff = [1: .treble]
        activeEndingNumbers = []
        endingStopsAfterThisMeasure = false
        octaveOffsetByStaff = [:]
        timeSymbol = .numbers
        keyIsMinor = false
        transposeChromatic = 0
        transposeOctaveChange = 0
    }

    private func startMeasure(number: String) {
        measureNumber = number
        measureNotes = []
        measurePosition = 0
        lastNoteStart = 0
        measureStartsRepeat = false
        measureEndsRepeat = false
        measureRepeatPlayCount = 2
        measureTempo = nil
        measureNavigation = MusicNavigationMarks()
        measureDirections = []
        measureEndBarStyle = .regular
        measureMultipleRestCount = nil
        measureRepeatSlashes = 0
    }

    /// True when the element being read sits directly inside `parent`.
    private func inside(_ parent: String) -> Bool {
        elementStack.dropLast().last == parent
    }

    private func finishMetronome() {
        guard !metronomeText.isEmpty else { return }
        let symbols = ["quarter": "♩", "eighth": "♪", "half": "𝅗𝅥", "whole": "𝅝", "16th": "𝅘𝅥𝅯"]
        let unit = (symbols[metronomeUnit] ?? metronomeUnit) + String(repeating: ".", count: metronomeDots)
        pendingDirectionKinds.append(.metronome("\(unit) = \(metronomeText)"))
    }

    private func finishMeasure() {
        partMeasures.append(MusicMeasure(
            number: measureNumber,
            notes: measureNotes,
            divisionsPerQuarter: divisionsPerQuarter,
            beatsPerMeasure: beatsPerMeasure,
            beatUnit: beatUnit,
            keyFifths: keyFifths,
            clefsByStaff: clefsByStaff,
            startsRepeat: measureStartsRepeat,
            endsRepeat: measureEndsRepeat,
            repeatPlayCount: measureRepeatPlayCount,
            endingNumbers: activeEndingNumbers,
            tempoBeatsPerMinute: measureTempo,
            navigation: measureNavigation,
            directions: measureDirections,
            endBarStyle: measureEndBarStyle,
            timeSymbol: timeSymbol,
            keyIsMinor: keyIsMinor,
            multipleRestCount: measureMultipleRestCount,
            measureRepeatSlashes: measureRepeatSlashes
        ))
        // An ending's right barline closes it after its own measure.
        if endingStopsAfterThisMeasure {
            activeEndingNumbers = []
            endingStopsAfterThisMeasure = false
        }
    }

    private func finishPart() {
        parts.append(MusicPart(
            id: currentPartID,
            name: partNamesByID[currentPartID] ?? currentPartID,
            staffCount: max(declaredStaffCount, highestStaffUsed),
            measures: partMeasures,
            transposeSemitones: transposeChromatic + 12 * transposeOctaveChange
        ))
    }

    /// Reads segno/coda/D.C./D.S./fine attributes of a `<sound>` element.
    private func recordNavigationMarks(from attributes: [String: String]) {
        if let label = attributes["segno"] { measureNavigation.segnoLabel = label }
        if let label = attributes["coda"] { measureNavigation.codaLabel = label }
        if let label = attributes["tocoda"] { measureNavigation.toCodaLabel = label }
        if let label = attributes["dalsegno"] { measureNavigation.dalSegnoLabel = label }
        if attributes["dacapo"] == "yes" { measureNavigation.isDaCapo = true }
        if attributes["fine"] != nil { measureNavigation.isFine = true }
    }

    /// Octave brackets: the notes' pitches are as played, so the staff position
    /// is moved by the bracket ("down" = 8va, written an octave lower).
    private func recordOctaveShift(attributes: [String: String]) {
        let size = Int(attributes["size"] ?? "") ?? 8
        let octaves = size >= 22 ? 3 : (size >= 15 ? 2 : 1)
        switch attributes["type"] {
        case "down":
            let label = octaves == 1 ? "8va" : (octaves == 2 ? "15ma" : "22ma")
            pendingDirectionKinds.append(.octaveShiftStart(label: label, octaveOffset: -octaves))
        case "up":
            let label = octaves == 1 ? "8vb" : (octaves == 2 ? "15mb" : "22mb")
            pendingDirectionKinds.append(.octaveShiftStart(label: label, octaveOffset: octaves))
        case "stop":
            pendingDirectionKinds.append(.octaveShiftStop)
        default:
            break
        }
    }

    private func finishDirection() {
        for kind in pendingDirectionKinds {
            measureDirections.append(MusicDirection(startDivision: measurePosition, staffNumber: directionStaff, kind: kind))
            // Octave brackets change how the following notes of the staff are written.
            switch kind {
            case .octaveShiftStart(_, let offset): octaveOffsetByStaff[directionStaff] = offset
            case .octaveShiftStop: octaveOffsetByStaff[directionStaff] = 0
            default: break
            }
        }
        pendingDirectionKinds = []
    }

    private func handleEnding(attributes: [String: String]) {
        switch attributes["type"] {
        case "start":
            activeEndingNumbers = (attributes["number"] ?? "")
                .split(separator: ",")
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        case "stop", "discontinue":
            endingStopsAfterThisMeasure = true
        default:
            break
        }
    }

    // MARK: Notes

    private func resetNoteState() {
        noteStep = nil
        noteAlter = 0
        noteOctave = nil
        noteIsRest = false
        noteIsChordMember = false
        noteIsGrace = false
        noteDuration = 0
        noteVoice = 1
        noteStaff = 1
        noteType = nil
        noteDotCount = 0
        noteTiesToNext = false
        noteTiedFromPrevious = false
        noteTupletActual = nil
        noteTupletNormal = nil
        noteSlurStartCount = 0
        noteSlurStopCount = 0
        noteOrnaments = []
        noteArticulations = []
        noteIsArpeggiated = false
        noteTremoloSlashes = 0
        noteTremoloIsSingle = false
        noteFingering = nil
        noteGlissandoStarts = false
        noteGlissandoStops = false
        noteIsSlashedGrace = false
        noteIsCue = false
        noteNotehead = .normal
        noteTremoloType = ""
        noteTwoNoteTremoloSlashes = 0
        noteWavyLineStarts = false
        noteWavyLineStops = false
    }

    private func handleDuration(text: String, parentElement: String) {
        let value = Int(text) ?? 0
        switch parentElement {
        case "note":
            noteDuration = value
        case "backup":
            measurePosition = max(0, measurePosition - value)
        case "forward":
            measurePosition += value
        default:
            break
        }
    }

    private func finishNote() {
        // A pitched note needs both a letter and an octave; otherwise skip it.
        var pitch: MusicPitch?
        if !noteIsRest {
            guard let step = noteStep, let octave = noteOctave else { return }
            pitch = MusicPitch(step: step, alter: noteAlter, octave: octave)
        }

        let startDivision = noteIsChordMember ? lastNoteStart : measurePosition
        let duration = noteIsGrace ? 0 : noteDuration
        var note = MusicNote(
            pitch: pitch,
            startDivision: startDivision,
            durationDivisions: duration,
            voice: noteVoice,
            staffNumber: noteStaff,
            noteType: noteType,
            dotCount: noteDotCount,
            isChordMember: noteIsChordMember,
            isGraceNote: noteIsGrace,
            tiesToNext: noteTiesToNext,
            tiedFromPrevious: noteTiedFromPrevious
        )
        if let actual = noteTupletActual, let normal = noteTupletNormal, actual > 0, normal > 0 {
            note.tuplet = MusicTupletRatio(actualNotes: actual, normalNotes: normal)
        }
        note.slurStartCount = noteSlurStartCount
        note.slurStopCount = noteSlurStopCount
        note.ornaments = noteOrnaments
        note.articulations = noteArticulations
        note.isArpeggiated = noteIsArpeggiated
        note.tremoloSlashes = noteTremoloSlashes
        note.fingering = noteFingering
        note.glissandoStarts = noteGlissandoStarts
        note.glissandoStops = noteGlissandoStops
        note.isSlashedGrace = noteIsGrace && noteIsSlashedGrace
        note.isCue = noteIsCue
        note.notehead = noteNotehead
        note.twoNoteTremoloStarts = noteTremoloType == "start"
        note.twoNoteTremoloStops = noteTremoloType == "stop"
        note.twoNoteTremoloSlashes = noteTwoNoteTremoloSlashes
        note.wavyLineStarts = noteWavyLineStarts
        note.wavyLineStops = noteWavyLineStops
        note.writtenOctaveOffset = octaveOffsetByStaff[noteStaff] ?? 0
        measureNotes.append(note)
        highestStaffUsed = max(highestStaffUsed, noteStaff)

        // Chord members and grace notes do not advance the position.
        if !noteIsChordMember, !noteIsGrace {
            lastNoteStart = measurePosition
            measurePosition += noteDuration
        }
    }
}
