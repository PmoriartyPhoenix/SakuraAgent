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
                lines += measureLines(measure, part: part, isFirst: measureIndex == 0, tempo: measureIndex == 0 ? score.initialTempoBeatsPerMinute : nil)
            }
            lines.append("  </part>")
        }
        lines.append("</score-partwise>")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func partID(_ index: Int, _ part: MusicPart) -> String { part.id.isEmpty ? "P\(index + 1)" : part.id }

    private static func measureLines(_ measure: MusicMeasure, part: MusicPart, isFirst: Bool, tempo: Double?) -> [String] {
        var lines = [#"    <measure number="\#(escaped(measure.number))">"#]
        lines.append("      <attributes>")
        lines.append("        <divisions>\(measure.divisionsPerQuarter)</divisions>")
        lines.append("        <key><fifths>\(measure.keyFifths)</fifths></key>")
        lines.append("        <time><beats>\(measure.beatsPerMeasure)</beats><beat-type>\(measure.beatUnit)</beat-type></time>")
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
        let staves = Set(measure.notes.map(\.staffNumber)).sorted()
        for (position, staff) in staves.enumerated() {
            if position > 0 {
                let length = measure.notes.filter { $0.staffNumber == staves[position - 1] && !$0.isChordMember }.map(\.durationDivisions).reduce(0, +)
                lines.append("      <backup><duration>\(length)</duration></backup>")
            }
            for note in measure.notes where note.staffNumber == staff { lines += noteLines(note, staffCount: part.staffCount) }
        }
        lines.append("    </measure>")
        return lines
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
        parts.append("</note>")
        return ["      " + parts.joined()]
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
