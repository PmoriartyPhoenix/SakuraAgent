import Foundation

/// Writes a score as MusicXML (partwise), the format every notation program reads. It covers what
/// Learn to Write and Compose can make: notes, rests, chords, dots, accidentals, clefs, key and time
/// signatures, tempo, and a transposing part.
nonisolated enum MusicXMLWriter {
    static func xml(for score: MusicScore) -> String {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<score-partwise version="3.1">"#,
            "  <work><work-title>\(escaped(score.title))</work-title></work>"
        ]
        if !score.composer.isEmpty {
            lines.append(#"  <identification><creator type="composer">\#(escaped(score.composer))</creator></identification>"#)
        }
        lines.append("  <part-list>")
        for (index, part) in score.parts.enumerated() {
            lines.append(#"    <score-part id="\#(partID(index, part))"><part-name>\#(escaped(part.name))</part-name></score-part>"#)
        }
        lines.append("  </part-list>")
        for (index, part) in score.parts.enumerated() {
            lines.append(#"  <part id="\#(partID(index, part))">"#)
            for (measureIndex, measure) in part.measures.enumerated() {
                lines += measureLines(
                    measure, part: part, isFirst: measureIndex == 0, tempo: measureIndex == 0 ? score.initialTempoBeatsPerMinute : nil,
                    previousEndings: measureIndex > 0 ? part.measures[measureIndex - 1].endingNumbers : [],
                    nextEndings: measureIndex + 1 < part.measures.count ? part.measures[measureIndex + 1].endingNumbers : []
                )
            }
            lines.append("  </part>")
        }
        lines.append("</score-partwise>")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func partID(_ index: Int, _ part: MusicPart) -> String { part.id.isEmpty ? "P\(index + 1)" : part.id }

    private static func measureLines(
        _ measure: MusicMeasure, part: MusicPart, isFirst: Bool, tempo: Double?,
        previousEndings: [Int] = [], nextEndings: [Int] = []
    ) -> [String] {
        var lines = [#"    <measure number="\#(escaped(measure.number))">"#]
        lines += barlineLines(measure, location: "left", previousEndings: previousEndings, nextEndings: nextEndings)
        lines.append("      <attributes>")
        lines.append("        <divisions>\(measure.divisionsPerQuarter)</divisions>")
        lines.append("        <key><fifths>\(measure.keyFifths)</fifths>\(measure.keyIsMinor ? "<mode>minor</mode>" : "")</key>")
        let symbol: String
        switch measure.timeSymbol {
        case .numbers: symbol = ""
        case .common: symbol = #" symbol="common""#
        case .cut: symbol = #" symbol="cut""#
        }
        lines.append("        <time\(symbol)><beats>\(measure.beatsPerMeasure)</beats><beat-type>\(measure.beatUnit)</beat-type></time>")
        if part.staffCount > 1 { lines.append("        <staves>\(part.staffCount)</staves>") }
        for staff in measure.clefsByStaff.keys.sorted() {
            guard let clef = measure.clefsByStaff[staff] else { continue }
            lines.append(#"        <clef number="\#(staff)"><sign>\#(clef.sign)</sign><line>\#(clef.line)</line></clef>"#)
        }
        if isFirst, part.transposeSemitones != 0 {
            lines.append("        <transpose><diatonic>\(part.transposeSemitones == -2 ? -1 : 0)</diatonic><chromatic>\(part.transposeSemitones)</chromatic></transpose>")
        }
        lines.append("      </attributes>")
        if let tempo { lines.append(#"      <direction><sound tempo="\#(Int(tempo.rounded()))"/></direction>"#) }
        else if !isFirst, let measureTempo = measure.tempoBeatsPerMinute { lines.append(#"      <direction><sound tempo="\#(Int(measureTempo.rounded()))"/></direction>"#) }
        let staves = Set(measure.notes.map(\.staffNumber)).sorted()
        for (position, staff) in staves.enumerated() {
            if position > 0 {
                let length = measure.notes.filter { $0.staffNumber == staves[position - 1] && !$0.isChordMember }.map(\.durationDivisions).reduce(0, +)
                lines.append("      <backup><duration>\(length)</duration></backup>")
            }
            lines += staffLines(measure, staff: staff, staffCount: part.staffCount)
        }
        lines += barlineLines(measure, location: "right", previousEndings: previousEndings, nextEndings: nextEndings)
        lines.append("    </measure>")
        return lines
    }

    /// One staff's notes in time order, with the directions (loudness, hairpins, pedal, words) at their places. A direction
    /// that falls inside a note is written after it, between a backup and a forward that return to the note's end.
    private static func staffLines(_ measure: MusicMeasure, staff: Int, staffCount: Int) -> [String] {
        let notes = measure.notes.filter { $0.staffNumber == staff }
        var directions = measure.directions.filter { $0.staffNumber == staff }.sorted { $0.startDivision < $1.startDivision }
        var lines: [String] = []
        var index = 0
        while index < notes.count {
            // A note and the chord members that follow it.
            var group = [notes[index]]
            index += 1
            while index < notes.count, notes[index].isChordMember { group.append(notes[index]); index += 1 }
            let start = group[0].startDivision
            let end = start + group[0].durationDivisions
            while let direction = directions.first, direction.startDivision <= start {
                lines += directionLines(direction, staffCount: staffCount)
                directions.removeFirst()
            }
            for note in group { lines += noteLines(note, staffCount: staffCount) }
            while let direction = directions.first, direction.startDivision < end {
                let back = end - direction.startDivision
                lines.append("      <backup><duration>\(back)</duration></backup>")
                lines += directionLines(direction, staffCount: staffCount)
                lines.append("      <forward><duration>\(back)</duration></forward>")
                directions.removeFirst()
            }
        }
        for direction in directions { lines += directionLines(direction, staffCount: staffCount) }
        return lines
    }

    private static func directionLines(_ direction: MusicDirection, staffCount: Int) -> [String] {
        let type: String
        switch direction.kind {
        case .dynamic(let name): type = "<dynamics><\(name)/></dynamics>"
        case .pedalStart: type = #"<pedal type="start" line="yes"/>"#
        case .pedalChange: type = #"<pedal type="change" line="yes"/>"#
        case .pedalStop: type = #"<pedal type="stop" line="yes"/>"#
        case .wedgeStart(let isCrescendo): type = #"<wedge type="\#(isCrescendo ? "crescendo" : "diminuendo")"/>"#
        case .wedgeStop: type = #"<wedge type="stop"/>"#
        case .octaveShiftStart(let label, let offset):
            let size = label.hasPrefix("22") ? 22 : (label.hasPrefix("15") ? 15 : 8)
            type = #"<octave-shift type="\#(offset < 0 ? "down" : "up")" size="\#(size)"/>"#
        case .octaveShiftStop: type = #"<octave-shift type="stop" size="8"/>"#
        case .words(let text): type = "<words>\(escaped(text))</words>"
        case .rehearsal(let text): type = "<rehearsal>\(escaped(text))</rehearsal>"
        case .metronome, .segno, .coda: return []
        }
        let staff = staffCount > 1 ? "<staff>\(direction.staffNumber)</staff>" : ""
        return ["      <direction><direction-type>\(type)</direction-type>\(staff)</direction>"]
    }

    /// Repeat signs, endings and the barline style. Left: a repeat start and the start of a first/second ending.
    /// Right: the end of an ending, a repeat end and double or final barlines.
    private static func barlineLines(_ measure: MusicMeasure, location: String, previousEndings: [Int], nextEndings: [Int]) -> [String] {
        var inner: [String] = []
        if location == "left" {
            if measure.startsRepeat { inner.append("<bar-style>heavy-light</bar-style>") }
            if !measure.endingNumbers.isEmpty, measure.endingNumbers != previousEndings {
                inner.append(#"<ending number="\#(measure.endingNumbers.map(String.init).joined(separator: ","))" type="start"/>"#)
            }
            if measure.startsRepeat { inner.append(#"<repeat direction="forward"/>"#) }
        } else {
            switch measure.endBarStyle {
            case .regular: break
            case .double: inner.append("<bar-style>light-light</bar-style>")
            case .final: inner.append("<bar-style>light-heavy</bar-style>")
            }
            if !measure.endingNumbers.isEmpty, measure.endingNumbers != nextEndings {
                inner.append(#"<ending number="\#(measure.endingNumbers.map(String.init).joined(separator: ","))" type="stop"/>"#)
            }
            if measure.endsRepeat { inner.append(#"<repeat direction="backward" times="\#(measure.repeatPlayCount)"/>"#) }
        }
        return inner.isEmpty ? [] : [#"      <barline location="\#(location)">\#(inner.joined())</barline>"#]
    }

    private static func noteLines(_ note: MusicNote, staffCount: Int) -> [String] {
        var parts = ["<note>"]
        if note.isChordMember { parts.append("<chord/>") }
        if let pitch = note.pitch {
            let alter = pitch.alter == 0 ? "" : "<alter>\(pitch.alter)</alter>"
            parts.append("<pitch><step>\(pitch.step.rawValue)</step>\(alter)<octave>\(pitch.octave)</octave></pitch>")
        } else {
            parts.append("<rest/>")
        }
        parts.append("<duration>\(note.durationDivisions)</duration>")
        if note.tiedFromPrevious { parts.append(#"<tie type="stop"/>"#) }
        if note.tiesToNext { parts.append(#"<tie type="start"/>"#) }
        parts.append("<voice>\(note.voice)</voice>")
        if let type = note.noteType { parts.append("<type>\(type.rawValue)</type>") }
        parts += Array(repeating: "<dot/>", count: note.dotCount)
        if staffCount > 1 { parts.append("<staff>\(note.staffNumber)</staff>") }
        parts += notationLines(note)
        parts.append("</note>")
        return ["      " + parts.joined()]
    }

    /// Slurs, ornaments, articulations, fingering and the other marks on one note.
    private static func notationLines(_ note: MusicNote) -> [String] {
        var inner: [String] = []
        if note.tiedFromPrevious { inner.append(#"<tied type="stop"/>"#) }
        if note.tiesToNext { inner.append(#"<tied type="start"/>"#) }
        for _ in 0..<note.slurStopCount { inner.append(#"<slur type="stop"/>"#) }
        for _ in 0..<note.slurStartCount { inner.append(#"<slur type="start"/>"#) }
        var ornaments: [String] = []
        for ornament in note.ornaments {
            switch ornament {
            case .trill: ornaments.append("<trill-mark/>")
            case .invertedMordent: ornaments.append("<inverted-mordent/>")
            case .mordent: ornaments.append("<mordent/>")
            case .turn: ornaments.append("<turn/>")
            case .fermata: break
            }
        }
        if note.tremoloSlashes > 0 { ornaments.append(#"<tremolo type="single">\#(note.tremoloSlashes)</tremolo>"#) }
        if !ornaments.isEmpty { inner.append("<ornaments>\(ornaments.joined())</ornaments>") }
        if note.ornaments.contains(.fermata) { inner.append("<fermata/>") }
        var articulations: [String] = []
        for articulation in note.articulations {
            switch articulation {
            case .staccato: articulations.append("<staccato/>")
            case .staccatissimo: articulations.append("<staccatissimo/>")
            case .accent: articulations.append("<accent/>")
            case .tenuto: articulations.append("<tenuto/>")
            case .marcato: articulations.append("<strong-accent/>")
            case .breathMark: articulations.append("<breath-mark/>")
            case .caesura: articulations.append("<caesura/>")
            }
        }
        if !articulations.isEmpty { inner.append("<articulations>\(articulations.joined())</articulations>") }
        if note.isArpeggiated { inner.append("<arpeggiate/>") }
        if note.glissandoStops { inner.append(#"<glissando type="stop" line-type="wavy"/>"#) }
        if note.glissandoStarts { inner.append(#"<glissando type="start" line-type="wavy"/>"#) }
        if let fingering = note.fingering, !fingering.isEmpty { inner.append("<technical><fingering>\(escaped(fingering))</fingering></technical>") }
        return inner.isEmpty ? [] : ["<notations>\(inner.joined())</notations>"]
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

nonisolated enum WrittenScoreStoreError: Error, Equatable {
    case emptyName
    case couldNotWrite
    case notFound
}

/// Keeps the pieces she writes as MusicXML files in one folder (Application Support by default), so
/// they open in any notation program too. It never overwrites a piece unless asked to replace it.
nonisolated struct WrittenScoreStore: Sendable {
    let directory: URL

    init(directory: URL = Self.defaultDirectory) { self.directory = directory }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/Music/Written", isDirectory: true)
    }

    /// A file name with nothing that could leave the folder or confuse the file system.
    static func safeFileName(_ name: String) -> String {
        let cleaned = name.map { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" ? $0 : "-" }
        return String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: " -.")).prefix(80).description
    }

    /// Saves a score; with `replacing` false a name already in use gets " 2", " 3" and so on.
    @discardableResult
    func save(_ score: MusicScore, named name: String, replacing: Bool = false) throws -> URL {
        let base = Self.safeFileName(name)
        guard !base.isEmpty else { throw WrittenScoreStoreError.emptyName }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var url = directory.appendingPathComponent(base).appendingPathExtension("musicxml")
            var counter = 2
            while !replacing, FileManager.default.fileExists(atPath: url.path) {
                url = directory.appendingPathComponent("\(base) \(counter)").appendingPathExtension("musicxml")
                counter += 1
            }
            var titled = score
            if titled.title.isEmpty { titled.title = name }
            try Data(MusicXMLWriter.xml(for: titled).utf8).write(to: url, options: .atomic)
            return url
        } catch {
            throw WrittenScoreStoreError.couldNotWrite
        }
    }

    /// The saved pieces, newest first.
    func list() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "musicxml" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
    }

    func load(_ url: URL) throws -> MusicScore {
        guard FileManager.default.fileExists(atPath: url.path) else { throw WrittenScoreStoreError.notFound }
        return try MusicXMLParser.parse(data: Data(contentsOf: url))
    }

    func delete(_ url: URL) throws {
        guard url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else { throw WrittenScoreStoreError.notFound }
        try FileManager.default.removeItem(at: url)
    }
}
