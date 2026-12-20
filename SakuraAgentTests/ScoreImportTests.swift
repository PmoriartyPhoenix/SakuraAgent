import Testing
import Foundation
@testable import SakuraAgent

/// A tiny Standard MIDI File writer for building test fixtures.
private struct TestMIDIFile {
    var ticksPerQuarter = 480
    /// (absolute tick, bytes of one event without the delta time)
    var events: [(tick: Int, bytes: [UInt8])] = []

    mutating func addNote(midi: Int, startTick: Int, endTick: Int, channel: UInt8 = 0) {
        events.append((startTick, [0x90 | channel, UInt8(midi), 90]))
        events.append((endTick, [0x80 | channel, UInt8(midi), 0]))
    }

    mutating func addMeta(type: UInt8, payload: [UInt8], tick: Int = 0) {
        events.append((tick, [0xFF, type, UInt8(payload.count)] + payload))
    }

    private func variableLength(_ value: Int) -> [UInt8] {
        var remaining = value
        var bytes = [UInt8(remaining & 0x7F)]
        remaining >>= 7
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0x7F) | 0x80, at: 0)
            remaining >>= 7
        }
        return bytes
    }

    func data() -> Data {
        var track: [UInt8] = []
        var previousTick = 0
        for event in events.sorted(by: { $0.tick < $1.tick }) {
            track += variableLength(event.tick - previousTick) + event.bytes
            previousTick = event.tick
        }
        track += [0x00, 0xFF, 0x2F, 0x00] // end of track
        var file: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 1]
        file += [UInt8(ticksPerQuarter >> 8), UInt8(ticksPerQuarter & 0xFF)]
        file += Array("MTrk".utf8)
        let length = track.count
        file += [UInt8(length >> 24), UInt8((length >> 16) & 0xFF), UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)]
        return Data(file + track)
    }
}

struct MIDIImportTests {
    @Test func readsNotesTempoTimeAndKey() throws {
        var file = TestMIDIFile()
        file.addMeta(type: 0x51, payload: [0x07, 0xA1, 0x20]) // 500000 µs = 120 BPM
        file.addMeta(type: 0x58, payload: [3, 2, 24, 8]) // 3/4
        file.addMeta(type: 0x59, payload: [0xFE, 0]) // 2 flats
        file.addMeta(type: 0x03, payload: Array("Test Piece".utf8))
        file.addNote(midi: 60, startTick: 0, endTick: 480)
        let content = try MIDIFileParser.parse(data: file.data())
        #expect(content.notes == [MIDINoteSpan(startTick: 0, endTick: 480, midiNumber: 60)])
        #expect(content.tempoBeatsPerMinute == 120)
        #expect(content.beatsPerMeasure == 3)
        #expect(content.beatUnit == 4)
        #expect(content.keyFifths == -2)
        #expect(content.title == "Test Piece")
    }

    @Test func percussionChannelIsIgnored() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 36, startTick: 0, endTick: 100, channel: 9)
        file.addNote(midi: 60, startTick: 0, endTick: 100)
        let content = try MIDIFileParser.parse(data: file.data())
        #expect(content.notes.map(\.midiNumber) == [60])
    }

    @Test func runningStatusAndZeroVelocityNoteOffAreHandled() throws {
        // Note on 60, then (running status) note on 62, then velocity-0 offs.
        let track: [UInt8] = [0x00, 0x90, 60, 90, 0x00, 62, 90, 0x60, 60, 0, 0x00, 62, 0, 0x00, 0xFF, 0x2F, 0x00]
        var bytes: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 1, 0x01, 0xE0] + Array("MTrk".utf8)
        bytes += [0, 0, 0, UInt8(track.count)]
        bytes += track
        let content = try MIDIFileParser.parse(data: Data(bytes))
        #expect(content.notes.count == 2)
        #expect(Set(content.notes.map(\.midiNumber)) == [60, 62])
        #expect(content.notes.allSatisfy { $0.endTick == 96 })
    }

    @Test func garbageIsRejected() {
        #expect(throws: MIDIImportError.malformedFile) { try MIDIFileParser.parse(data: Data("not midi at all".utf8)) }
        #expect(throws: MIDIImportError.malformedFile) { try MIDIFileParser.parse(data: Data()) }
    }

    @Test func smpteTimeDivisionIsRejected() {
        let bytes: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 0, 0xE7, 0x28]
        #expect(throws: MIDIImportError.unsupportedTimeDivision) { try MIDIFileParser.parse(data: Data(bytes)) }
    }

    @Test func fileWithoutNotesThrowsWhenBuildingAScore() throws {
        let file = TestMIDIFile()
        let content = try MIDIFileParser.parse(data: file.data())
        #expect(throws: MIDIImportError.noNotes) { try MIDIScoreBuilder.buildScore(from: content, fallbackTitle: "x") }
    }

    @Test func quarterNotesBecomeOneMeasureOfFourQuarters() throws {
        var file = TestMIDIFile()
        for beat in 0..<4 { file.addNote(midi: 64, startTick: beat * 480, endTick: (beat + 1) * 480) }
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Four")
        let measure = try #require(score.parts.first?.measures.first)
        #expect(score.measureCount == 1)
        #expect(measure.notes.count == 4)
        #expect(measure.notes.allSatisfy { $0.durationDivisions == 24 && $0.noteType == .quarter })
        #expect(measure.notes.map(\.startDivision) == [0, 24, 48, 72])
        #expect(score.title == "Four")
    }

    @Test func handsSplitAtMiddleCIntoTwoStaves() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 72, startTick: 0, endTick: 1920) // C5, whole note, upper
        file.addNote(midi: 48, startTick: 0, endTick: 1920) // C3, whole note, lower
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Hands")
        let part = try #require(score.parts.first)
        #expect(part.staffCount == 2)
        let notes = part.measures[0].notes.filter { !$0.isRest }
        #expect(notes.first { $0.pitch?.midiNumber == 72 }?.staffNumber == 1)
        #expect(notes.first { $0.pitch?.midiNumber == 48 }?.staffNumber == 2)
        #expect(part.measures[0].clefsByStaff == [1: .treble, 2: .bass])
    }

    @Test func simultaneousNotesOfEqualLengthFormAChord() throws {
        var file = TestMIDIFile()
        for midi in [60, 64, 67] { file.addNote(midi: midi, startTick: 0, endTick: 960) }
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Chord")
        let notes = try #require(score.parts.first?.measures.first?.notes.filter { !$0.isRest })
        #expect(notes.count == 3)
        #expect(notes.filter(\.isChordMember).count == 2)
        #expect(Set(notes.map(\.startDivision)) == [0])
        #expect(notes.allSatisfy { $0.voice == notes[0].voice })
    }

    @Test func overlappingNotesGoToSeparateVoices() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 72, startTick: 0, endTick: 960)
        file.addNote(midi: 76, startTick: 480, endTick: 1440)
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Voices")
        let notes = try #require(score.parts.first?.measures.first?.notes.filter { !$0.isRest })
        #expect(Set(notes.map(\.voice)).count == 2)
    }

    @Test func noteAcrossABarlineIsSplitAndTied() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 60, startTick: 960, endTick: 2880) // starts beat 3, lasts 4 beats
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Tie")
        let measures = try #require(score.parts.first?.measures)
        #expect(measures.count == 2)
        let first = try #require(measures[0].notes.first { !$0.isRest })
        let second = try #require(measures[1].notes.first { !$0.isRest })
        #expect(first.tiesToNext && !first.tiedFromPrevious)
        #expect(second.tiedFromPrevious && !second.tiesToNext)
        #expect(first.durationDivisions + second.durationDivisions == 96)
    }

    @Test func gapsAreFilledWithRestsSoMeasuresAreComplete() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 60, startTick: 480, endTick: 960) // beat 2 only
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Rests")
        let measure = try #require(score.parts.first?.measures.first)
        #expect(measure.notes.reduce(0) { $0 + $1.durationDivisions } == measure.fullMeasureDivisions)
        #expect(measure.notes.filter(\.isRest).count == 2)
    }

    @Test func flatKeySignatureSpellsBlackKeysWithFlats() throws {
        var file = TestMIDIFile()
        file.addMeta(type: 0x59, payload: [0xFF, 0]) // one flat (F major)
        file.addNote(midi: 70, startTick: 0, endTick: 480) // B♭4
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "Flat")
        let pitch = try #require(score.parts.first?.measures.first?.notes.first { !$0.isRest }?.pitch)
        #expect(pitch == MusicPitch(step: .b, alter: -1, octave: 4))
    }

    @Test func pickupMeasureIsShortAndNumberedZero() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 67, startTick: 0, endTick: 480) // one-beat pickup
        for beat in 0..<4 { file.addNote(midi: 72, startTick: 480 + beat * 480, endTick: 960 + beat * 480) }
        let content = try MIDIFileParser.parse(data: file.data())
        let score = try MIDIScoreBuilder.buildScore(from: content, fallbackTitle: "Pickup", pickupQuarterNotes: 1)
        let measures = try #require(score.parts.first?.measures)
        #expect(measures.count == 2)
        #expect(measures.map(\.number) == ["0", "1"])
        // The pickup holds just its own note, at the start of the measure, with no padding rests.
        #expect(measures[0].notes.count == 1)
        #expect(measures[0].notes[0].startDivision == 0)
        #expect(measures[0].notes[0].pitch?.midiNumber == 67)
        // The first full measure is complete.
        #expect(measures[1].notes.filter { !$0.isRest }.count == 4)
    }

    @Test func noPickupLeavesNumberingAlone() throws {
        var file = TestMIDIFile()
        file.addNote(midi: 60, startTick: 0, endTick: 480)
        let score = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "x")
        #expect(score.parts[0].measures.map(\.number) == ["1"])
        // A pickup as long as the measure (or longer) is ignored rather than breaking the layout.
        let tooLong = try MIDIScoreBuilder.buildScore(from: MIDIFileParser.parse(data: file.data()), fallbackTitle: "x", pickupQuarterNotes: 10)
        #expect(tooLong.measureCount >= 1)
    }

    @Test func writablePiecesAddUpAndUseDots() {
        #expect(MIDIScoreBuilder.writablePieces(of: 36).map(\.divisions) == [36])
        #expect(MIDIScoreBuilder.writablePieces(of: 36).first?.dots == 1)
        for duration in 1...96 {
            #expect(MIDIScoreBuilder.writablePieces(of: duration).reduce(0) { $0 + $1.divisions } == duration)
        }
    }

    @Test func quantizingSnapsToSixteenthsAndTriplets() {
        #expect(MIDIScoreBuilder.quantize(ticks: 125, ticksPerQuarter: 480) == 6) // slightly off a 16th
        #expect(MIDIScoreBuilder.quantize(ticks: 160, ticksPerQuarter: 480) == 8) // triplet eighth
        #expect(MIDIScoreBuilder.quantize(ticks: 480, ticksPerQuarter: 480) == 24)
    }
}

struct MXLArchiveReaderTests {
    /// Builds an `.mxl` (zip) on disk using the system `zip`, returns its bytes.
    private func makeArchive(containerXML: String?, scoreFileName: String, scoreXML: String) async throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mxl-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var entries = [scoreFileName]
        try scoreXML.write(to: folder.appendingPathComponent(scoreFileName), atomically: true, encoding: .utf8)
        if let containerXML {
            try containerXML.write(to: folder.appendingPathComponent("META-INF/container.xml"), atomically: true, encoding: .utf8)
            entries.append("META-INF/container.xml")
        }
        let output = folder.appendingPathComponent("out.mxl")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = folder
        process.arguments = ["-q", output.path] + entries
        try process.run()
        process.waitUntilExit()
        return try Data(contentsOf: output)
    }

    private let scoreXML = """
    <?xml version="1.0"?>
    <score-partwise><work><work-title>From MXL</work-title></work>
    <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
    </measure></part></score-partwise>
    """

    private func container(for path: String) -> String {
        "<?xml version=\"1.0\"?><container><rootfiles><rootfile full-path=\"\(path)\"/></rootfiles></container>"
    }

    @Test func readsTheScoreNamedInTheContainer() async throws {
        let archive = try await makeArchive(containerXML: container(for: "score.xml"), scoreFileName: "score.xml", scoreXML: scoreXML)
        let xml = try await MXLArchiveReader().musicXMLData(fromArchive: archive)
        let score = try MusicXMLParser.parse(data: xml)
        #expect(score.title == "From MXL")
    }

    @Test func missingContainerThrows() async throws {
        let archive = try await makeArchive(containerXML: nil, scoreFileName: "score.xml", scoreXML: scoreXML)
        await #expect(throws: MXLArchiveError.missingRootFile) {
            _ = try await MXLArchiveReader().musicXMLData(fromArchive: archive)
        }
    }

    @Test func unsafeRootFilePathIsRejected() async throws {
        let archive = try await makeArchive(containerXML: container(for: "../escape.xml"), scoreFileName: "score.xml", scoreXML: scoreXML)
        await #expect(throws: MXLArchiveError.unsafeOrMissingEntry) {
            _ = try await MXLArchiveReader().musicXMLData(fromArchive: archive)
        }
    }

    @Test func notAnArchiveThrows() async {
        await #expect(throws: MXLArchiveError.missingRootFile) {
            _ = try await MXLArchiveReader().musicXMLData(fromArchive: Data("plain text".utf8))
        }
    }

    @Test func relativePathSafetyRules() {
        #expect(MXLArchiveReader.isSafeRelativePath("score.xml"))
        #expect(MXLArchiveReader.isSafeRelativePath("folder/score.xml"))
        #expect(!MXLArchiveReader.isSafeRelativePath("/etc/passwd"))
        #expect(!MXLArchiveReader.isSafeRelativePath("../score.xml"))
        #expect(!MXLArchiveReader.isSafeRelativePath("a/../../b.xml"))
        #expect(!MXLArchiveReader.isSafeRelativePath(""))
    }

    @Test func rootFilePathComesFromTheFirstRootfile() {
        let xml = "<container><rootfiles><rootfile full-path=\"a.xml\"/><rootfile full-path=\"b.xml\"/></rootfiles></container>"
        #expect(MXLArchiveReader.rootFilePath(inContainerXML: Data(xml.utf8)) == "a.xml")
        #expect(MXLArchiveReader.rootFilePath(inContainerXML: Data("<x/>".utf8)) == nil)
    }
}

struct ScoreImporterTests {
    private let simpleXML = """
    <?xml version="1.0"?>
    <score-partwise>
    <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
    </measure></part></score-partwise>
    """

    @Test func musicXMLWithoutTitleGetsTheFileName() async throws {
        let score = try await ScoreImporter().importScore(data: Data(simpleXML.utf8), fileExtension: "MusicXML", fallbackTitle: "My Piece")
        #expect(score.title == "My Piece")
    }

    @Test func midiExtensionsAreRoutedToTheMIDIImporter() async throws {
        var file = TestMIDIFile()
        file.addNote(midi: 60, startTick: 0, endTick: 480)
        for fileExtension in ["mid", "midi"] {
            let score = try await ScoreImporter().importScore(data: file.data(), fileExtension: fileExtension, fallbackTitle: "Tune")
            #expect(score.title == "Tune")
            #expect(score.measureCount == 1)
        }
    }

    @Test func unsupportedExtensionThrows() async {
        await #expect(throws: ScoreImportError.unsupportedFileType("pdf")) {
            _ = try await ScoreImporter().importScore(data: Data(), fileExtension: "pdf", fallbackTitle: "x")
        }
    }

    @Test func missingFileThrowsUnreadable() async {
        let missing = URL(fileURLWithPath: "/nonexistent/score.musicxml")
        await #expect(throws: ScoreImportError.unreadableFile) {
            _ = try await ScoreImporter().importScore(from: missing)
        }
    }

    @Test func importsFromAFileURL() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).musicxml")
        try simpleXML.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let score = try await ScoreImporter().importScore(from: url)
        #expect(score.parts.count == 1)
        #expect(score.title.hasPrefix("import-"))
    }

    @Test func supportedExtensionsListIsComplete() {
        #expect(Set(ScoreImporter.supportedFileExtensions) == ["musicxml", "xml", "mxl", "mid", "midi"])
    }
}
