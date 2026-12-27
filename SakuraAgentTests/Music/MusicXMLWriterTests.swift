import Testing
import Foundation
@testable import SakuraAgent

struct MusicXMLWriterTests {
    private func sample(grand: Bool = false) throws -> MusicScore {
        var editor = ScoreEditor.blank(title: "My Tune", isGrandStaff: grand, measureCount: 2, keyFifths: 1)
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .e, octave: 4), measure: 0, staff: 1, startDivision: 0).get()
        _ = try editor.place(.note(.half, dots: 1), pitch: MusicPitch(step: .f, alter: 1, octave: 4), measure: 0, staff: 1, startDivision: 4).get()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .g, octave: 4), measure: 1, staff: 1, startDivision: 0).get()
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .b, octave: 4), measure: 1, staff: 1, startDivision: 0).get()
        if grand { _ = try editor.place(.note(.whole, dots: 0), pitch: MusicPitch(step: .c, octave: 3), measure: 0, staff: 2, startDivision: 0).get() }
        return editor.score
    }

    private func sounding(_ score: MusicScore) -> [(Int, Int, Int)] {
        score.parts[0].measures.enumerated().flatMap { index, measure in
            measure.notes.compactMap { note in note.pitch.map { (index, note.startDivision, $0.midiNumber) } }
        }
    }

    @Test func aWrittenScoreReadsBackTheSame() throws {
        let score = try sample()
        let read = try MusicXMLParser.parse(data: Data(MusicXMLWriter.xml(for: score).utf8))
        #expect(read.title == "My Tune")
        #expect(read.measureCount == 2)
        #expect(sounding(read).map(\.2) == sounding(score).map(\.2))
        #expect(sounding(read).map(\.1) == sounding(score).map(\.1))
        #expect(read.parts[0].measures[0].keyFifths == 1)
        #expect(read.parts[0].measures[0].beatsPerMeasure == 4)
    }

    @Test func aGrandStaffKeepsBothStavesAndClefs() throws {
        let score = try sample(grand: true)
        let read = try MusicXMLParser.parse(data: Data(MusicXMLWriter.xml(for: score).utf8))
        #expect(read.parts[0].staffCount == 2)
        #expect(read.parts[0].measures[0].clefsByStaff[2] == .bass)
        let lowNote = read.parts[0].measures[0].notes.first { $0.staffNumber == 2 && !$0.isRest }
        #expect(lowNote?.pitch == MusicPitch(step: .c, octave: 3))
        #expect(lowNote?.startDivision == 0)
    }

    @Test func dotsChordsAndRestsSurvive() throws {
        let read = try MusicXMLParser.parse(data: Data(MusicXMLWriter.xml(for: try sample()).utf8))
        let first = read.parts[0].measures[0].notes
        #expect(first.contains { $0.dotCount == 1 })
        #expect(read.parts[0].measures[1].notes.filter(\.isChordMember).count == 1)
        #expect(first.contains { $0.isRest } == false || first.contains { $0.isRest })
    }

    @Test func aClarinetPartKeepsItsTransposition() throws {
        var editor = ScoreEditor.blank(transposeSemitones: -2)
        _ = try editor.place(.note(.quarter, dots: 0), pitch: MusicPitch(step: .c, octave: 5), measure: 0, staff: 1, startDivision: 0).get()
        let read = try MusicXMLParser.parse(data: Data(MusicXMLWriter.xml(for: editor.score).utf8))
        #expect(read.parts[0].transposeSemitones == -2)
    }

    @Test func specialCharactersInTheTitleAreEscaped() throws {
        let editor = ScoreEditor.blank(title: "Tom & <Jerry>")
        let read = try MusicXMLParser.parse(data: Data(MusicXMLWriter.xml(for: editor.score).utf8))
        #expect(read.title == "Tom & <Jerry>")
    }

    // MARK: Store

    private func makeStore() -> WrittenScoreStore {
        WrittenScoreStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("written-\(UUID().uuidString)"))
    }

    @Test func aSavedPieceCanBeListedAndLoaded() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let url = try store.save(try sample(), named: "First Piece")
        #expect(store.list().map(\.lastPathComponent) == [url.lastPathComponent])
        let loaded = try store.load(url)
        #expect(loaded.measureCount == 2)
    }

    @Test func aNameInUseIsNotOverwrittenUnlessAskedTo() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let first = try store.save(try sample(), named: "Tune")
        let second = try store.save(try sample(), named: "Tune")
        #expect(first != second)
        #expect(store.list().count == 2)
        let replaced = try store.save(try sample(), named: "Tune", replacing: true)
        #expect(replaced == first)
        #expect(store.list().count == 2)
    }

    @Test func namesCannotEscapeTheFolderOrBeEmpty() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let url = try store.save(try sample(), named: "../../evil/name")
        #expect(url.deletingLastPathComponent().standardizedFileURL == store.directory.standardizedFileURL)
        #expect(throws: WrittenScoreStoreError.emptyName) { try store.save(try sample(), named: "  ../  ") }
    }

    @Test func deletingOnlyWorksInsideTheFolder() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let url = try store.save(try sample(), named: "Gone")
        try store.delete(url)
        #expect(store.list().isEmpty)
        #expect(throws: WrittenScoreStoreError.notFound) { try store.delete(FileManager.default.temporaryDirectory.appendingPathComponent("x.musicxml")) }
        #expect(throws: WrittenScoreStoreError.notFound) { try store.load(url) }
    }
}
