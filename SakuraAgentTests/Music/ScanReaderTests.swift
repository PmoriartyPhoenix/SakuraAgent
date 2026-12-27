import Testing
import Foundation
@testable import SakuraAgent

private func measure(number: String, divisions: Int = 4, beats: Int = 4, notes: [MusicNote], clefs: [Int: MusicClef] = [1: .treble]) -> MusicMeasure {
    MusicMeasure(number: number, notes: notes, divisionsPerQuarter: divisions, beatsPerMeasure: beats, beatUnit: 4, keyFifths: 0,
                 clefsByStaff: clefs, startsRepeat: false, endsRepeat: false, repeatPlayCount: 2, endingNumbers: [], tempoBeatsPerMinute: nil)
}

private func note(_ midiStep: MusicPitchStep = .c, octave: Int = 4, start: Int, duration: Int, staff: Int = 1, voice: Int = 1) -> MusicNote {
    MusicNote(pitch: MusicPitch(step: midiStep, octave: octave), startDivision: start, durationDivisions: duration, voice: voice, staffNumber: staff,
              noteType: .quarter, dotCount: 0, isChordMember: false, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false)
}

private func score(_ measures: [MusicMeasure], transpose: Int = 0) -> MusicScore {
    MusicScore(title: "t", composer: "", parts: [MusicPart(id: "P1", name: "p", staffCount: 1, measures: measures, transposeSemitones: transpose)], initialTempoBeatsPerMinute: nil)
}

struct ScoreRecognitionValidatorTests {
    private var fullMeasure: [MusicNote] { (0..<4).map { note(start: $0 * 4, duration: 4) } }

    @Test func aCorrectScoreHasNothingToLookAt() {
        #expect(ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: fullMeasure)])).isEmpty)
    }

    @Test func aMeasureWithTheWrongTotalIsFlaggedWithBothLengths() {
        let short = Array(fullMeasure.prefix(3))
        let issues = ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: fullMeasure), measure(number: "2", notes: short)]))
        #expect(issues == [ScoreRecognitionIssue(measureNumber: "2", measureIndex: 1, kind: .durationMismatch(staff: 1, voice: 1, found: 12, expected: 16))])
        #expect(ScoreRecognitionValidator.measuresNeedingALook(issues) == [1])
    }

    @Test func aShortFirstMeasureIsAPickupNotAMistake() {
        let pickup = [note(start: 0, duration: 4)]
        #expect(ScoreRecognitionValidator.issues(in: score([measure(number: "0", notes: pickup), measure(number: "1", notes: fullMeasure)])).isEmpty)
        // A short measure later in the piece is still flagged.
        #expect(!ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: fullMeasure), measure(number: "2", notes: pickup)])).isEmpty)
    }

    @Test func chordsGraceNotesAndSeparateVoicesAreNotDoubleCounted() {
        var chord = note(.e, start: 0, duration: 4)
        chord = MusicNote(pitch: chord.pitch, startDivision: 0, durationDivisions: 4, voice: 1, staffNumber: 1, noteType: .quarter, dotCount: 0,
                          isChordMember: true, isGraceNote: false, tiesToNext: false, tiedFromPrevious: false)
        let lowerVoice = [note(.c, octave: 3, start: 0, duration: 16, voice: 2)]
        let issues = ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: fullMeasure + [chord] + lowerVoice)]))
        #expect(issues.isEmpty)
    }

    @Test func aNoteTheInstrumentCannotPlayIsFlaggedOncePerPitch() {
        let high = [note(.c, octave: 8, start: 0, duration: 16)]
        let issues = ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: high)]), instrument: .bFlatClarinet)
        #expect(issues.count == 1)
        guard case .outOfRange = issues.first?.kind else { Issue.record("expected an out-of-range issue"); return }
    }

    @Test func theClarinetsWrittenPitchIsTransposedBeforeTheRangeCheck() {
        // Written C7 sounds B♭6 (MIDI 94), the top of the range, so it is fine.
        let top = [note(.c, octave: 7, start: 0, duration: 16)]
        #expect(ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: top)], transpose: -2), instrument: .bFlatClarinet).isEmpty)
    }

    @Test func aMissingClefIsFlagged() {
        let issues = ScoreRecognitionValidator.issues(in: score([measure(number: "1", notes: fullMeasure, clefs: [:])]))
        #expect(issues.contains { $0.kind == .missingClef(staff: 1) })
    }

    @Test func multiMeasureRestsAreNotChecked() {
        var rest = measure(number: "1", notes: [])
        rest.multipleRestCount = 4
        #expect(ScoreRecognitionValidator.issues(in: score([rest])).isEmpty)
    }
}

struct MusicReaderLicenseTests {
    private let audiveris = MusicReaderComponent(name: "Audiveris", version: "5.11.0", license: "AGPL-3.0",
        licenseURL: URL(string: "https://example.com/l")!, sourceURL: URL(string: "https://example.com/s")!, approximateDownloadMegabytes: 85)
    private let permissive = MusicReaderComponent(name: "Tool", version: "1", license: "MIT",
        licenseURL: URL(string: "https://example.com/l")!, sourceURL: URL(string: "https://example.com/s")!, approximateDownloadMegabytes: 1)

    private func makeStore() -> MusicReaderLicenseAcceptanceStore {
        MusicReaderLicenseAcceptanceStore(defaults: UserDefaults(suiteName: "MusicReaderLicenseTests-\(UUID().uuidString)")!)
    }

    @Test func onlyNonPermissiveOrUnknownLicensesNeedTheWarning() {
        for license in ["MIT", "Apache-2.0", "BSD-3-Clause", "ISC", "PSF-2.0"] { #expect(LicenseWarningPolicy.isPermissive(license)) }
        for license in ["AGPL-3.0", "GPL-2.0", "Something-Custom", ""] { #expect(!LicenseWarningPolicy.isPermissive(license)) }
        #expect(LicenseWarningPolicy.componentsNeedingWarning([audiveris, permissive]) == [audiveris])
    }

    @Test func acceptanceIsRememberedForTheSameLicenseAndReturnsWhenItChanges() {
        let store = makeStore()
        #expect(store.componentsNeedingAcceptance([audiveris, permissive]) == [audiveris])
        store.recordAcceptance(of: [audiveris])
        #expect(store.componentsNeedingAcceptance([audiveris]).isEmpty)
        let newVersion = MusicReaderComponent(name: "Audiveris", version: "5.12.0", license: "AGPL-3.0", licenseURL: audiveris.licenseURL, sourceURL: audiveris.sourceURL, approximateDownloadMegabytes: 90)
        #expect(store.componentsNeedingAcceptance([newVersion]).isEmpty)
        let newLicense = MusicReaderComponent(name: "Audiveris", version: "6.0.0", license: "GPL-3.0", licenseURL: audiveris.licenseURL, sourceURL: audiveris.sourceURL, approximateDownloadMegabytes: 90)
        #expect(store.componentsNeedingAcceptance([newLicense]) == [newLicense])
        let extra = MusicReaderComponent(name: "Other", version: "1", license: "GPL-3.0", licenseURL: audiveris.licenseURL, sourceURL: audiveris.sourceURL, approximateDownloadMegabytes: 1)
        #expect(store.componentsNeedingAcceptance([audiveris, extra]) == [extra])
    }
}

private let readerReleaseJSON = """
{"tag_name":"5.11.0","assets":[
 {"name":"Audiveris-5.11.0-macosx-arm64.dmg","size":84929243,"digest":"sha256:\(String(repeating: "a", count: 64))","browser_download_url":"https://github.com/Audiveris/audiveris/releases/download/5.11.0/Audiveris-5.11.0-macosx-arm64.dmg"},
 {"name":"Audiveris-5.11.0-macosx-x86_64.dmg","size":87065977,"digest":"sha256:\(String(repeating: "b", count: 64))","browser_download_url":"https://github.com/Audiveris/audiveris/releases/download/5.11.0/Audiveris-5.11.0-macosx-x86_64.dmg"},
 {"name":"Audiveris-5.11.0-windows-x86_64.msi","size":1,"digest":null,"browser_download_url":"https://github.com/x"}
]}
""".data(using: .utf8)!

private struct ReaderFeed: RuntimeFeedFetching {
    let json: Data
    func data(from url: URL) async throws -> Data { json }
}

struct MusicReaderReleaseTests {
    @Test func theReleaseForThisProcessorCarriesItsPublishedDigest() throws {
        let arm = try MusicReaderReleaseResolver.release(from: readerReleaseJSON, architecture: .arm64)
        #expect(arm.version == "5.11.0")
        #expect(arm.sha256 == String(repeating: "a", count: 64))
        #expect(arm.downloadURL.lastPathComponent == "Audiveris-5.11.0-macosx-arm64.dmg")
        let intel = try MusicReaderReleaseResolver.release(from: readerReleaseJSON, architecture: .x64)
        #expect(intel.sha256 == String(repeating: "b", count: 64))
    }

    @Test func aMissingDigestOrUnknownFeedIsRefused() {
        let noDigest = String(decoding: readerReleaseJSON, as: UTF8.self).replacingOccurrences(of: "sha256:\(String(repeating: "a", count: 64))", with: "md5:zz")
        #expect(throws: RuntimeDownloadError.checksumMissing) {
            try MusicReaderReleaseResolver.release(from: Data(noDigest.utf8), architecture: .arm64)
        }
        #expect(throws: RuntimeDownloadError.feedUnreadable) {
            try MusicReaderReleaseResolver.release(from: Data("nope".utf8), architecture: .arm64)
        }
    }

    @Test func onlyTheOfficialRepositoryIsAllowed() {
        #expect(MusicReaderDownloadPolicy.isAllowed(URL(string: "https://github.com/Audiveris/audiveris/releases/download/5.11.0/x.dmg")!))
        #expect(!MusicReaderDownloadPolicy.isAllowed(URL(string: "https://github.com/someone/audiveris/releases/download/5.11.0/x.dmg")!))
        #expect(!MusicReaderDownloadPolicy.isAllowed(URL(string: "http://github.com/Audiveris/audiveris/releases/download/5.11.0/x.dmg")!))
    }

    @Test func theLicenseComponentNamesAudiverisAsAGPL() throws {
        let release = try MusicReaderReleaseResolver.release(from: readerReleaseJSON, architecture: .arm64)
        let component = MusicReaderReleaseResolver.component(for: release)
        #expect(component.license == "AGPL-3.0")
        #expect(component.approximateDownloadMegabytes == 84)
        #expect(LicenseWarningPolicy.componentsNeedingWarning([component]) == [component])
    }

    @Test func updateChecksMakeNoRequestWhenNothingIsInstalled() async {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("reader-none-\(UUID().uuidString)")
        let checker = MusicReaderUpdateChecker(state: MusicReaderInstallState(paths: MusicReaderPaths(root: empty)),
                                               resolver: MusicReaderReleaseResolver(fetcher: ReaderFeed(json: Data("boom".utf8)), architecture: .arm64))
        #expect(await checker.availableUpdate() == nil)
    }
}

private struct ReaderDownloader: EmbeddedOllamaArchiveDownloading {
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("reader-\(UUID().uuidString).dmg")
        try Data("image".utf8).write(to: file)
        return file
    }
}

private struct ReaderHash: RuntimeArchiveTooling {
    let hash: String
    func sha256(of file: URL) throws -> String { hash }
    func entryPaths(of archive: URL) async throws -> [String] { [] }
    func extract(archive: URL, into directory: URL) async throws {}
}

private struct FakeImageTools: MusicReaderDiskImageTooling {
    var createProgram = true
    func extractApp(fromImage image: URL, to destination: URL) async throws {
        guard createProgram else { try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true); return }
        let program = destination.appendingPathComponent("Contents/MacOS/Audiveris")
        try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    }
}

private struct VersionOutput: ProcessRunner {
    let lines: [String]
    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { c in for l in lines { c.yield(ProcessOutputLine(stream: .standardOutput, text: l)) }; c.finish() }
    }
}

struct MusicReaderInstallerTests {
    private let hash = String(repeating: "d", count: 64)
    private var release: MusicReaderRelease {
        MusicReaderRelease(version: "5.11.0", downloadURL: URL(string: "https://github.com/Audiveris/audiveris/releases/download/5.11.0/a.dmg")!, sha256: hash, sizeBytes: 1)
    }

    private func makeInstaller(root: URL, hash: String? = nil, tools: FakeImageTools = FakeImageTools(), output: [String] = ["Audiveris 5.11.0"], space: Bool = true) -> MusicReaderInstaller {
        MusicReaderInstaller(paths: MusicReaderPaths(root: root), downloader: ReaderDownloader(), imageTools: tools,
                             hashTools: ReaderHash(hash: hash ?? self.hash), processRunner: VersionOutput(lines: output), hasSufficientDiskSpace: { space })
    }

    private func makeRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("reader-root-\(UUID().uuidString)", isDirectory: true) }

    @Test func aGoodDownloadInstallsAndIsRecorded() async throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        try await makeInstaller(root: root).install(release)
        let state = MusicReaderInstallState(paths: MusicReaderPaths(root: root))
        #expect(state.isInstalled)
        #expect(state.installedRecord()?.version == "5.11.0")
        #expect(state.installedRecord()?.license == "AGPL-3.0")
    }

    @Test func aWrongChecksumInstallsNothing() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.checksumMismatch) {
            try await makeInstaller(root: root, hash: String(repeating: "e", count: 64)).install(release)
        }
        #expect(!MusicReaderInstallState(paths: MusicReaderPaths(root: root)).isInstalled)
    }

    @Test func anImageWithoutTheProgramOrOneThatPrintsNothingIsRejected() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.programMissingFromArchive) {
            try await makeInstaller(root: root, tools: FakeImageTools(createProgram: false)).install(release)
        }
        await #expect(throws: RuntimeDownloadError.self) {
            try await makeInstaller(root: root, output: []).install(release)
        }
        #expect(!MusicReaderInstallState(paths: MusicReaderPaths(root: root)).isInstalled)
    }

    @Test func aForeignAddressOrFullDiskStopsBeforeDownloading() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let foreign = MusicReaderRelease(version: "1", downloadURL: URL(string: "https://example.com/a.dmg")!, sha256: hash, sizeBytes: 1)
        await #expect(throws: RuntimeDownloadError.unsafeDownloadAddress) { try await makeInstaller(root: root).install(foreign) }
        await #expect(throws: RuntimeDownloadError.notEnoughDiskSpace) { try await makeInstaller(root: root, space: false).install(release) }
    }

    @Test func removingTheReaderDeletesItsFilesOnly() async throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let installer = makeInstaller(root: root)
        try await installer.install(release)
        try installer.remove()
        #expect(!MusicReaderInstallState(paths: MusicReaderPaths(root: root)).isInstalled)
    }

    @Test func aHalfFinishedInstallDoesNotCountAsInstalled() throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: MusicReaderPaths(root: root).installRecord)
        #expect(!MusicReaderInstallState(paths: MusicReaderPaths(root: root)).isInstalled)
    }
}

/// A fake reader program: writes a MusicXML file into the output folder it is given.
private struct WritingRunner: ProcessRunner {
    let writeScore: Bool
    let hang: Bool
    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        let output = arguments.firstIndex(of: "-output").map { arguments[$0 + 1] }
        return AsyncStream { continuation in
            let task = Task {
                if hang { try? await Task.sleep(for: .seconds(60)); continuation.finish(); return }
                if writeScore, let output {
                    let folder = URL(fileURLWithPath: output).appendingPathComponent("page", isDirectory: true)
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let xml = """
                    <?xml version="1.0" encoding="UTF-8"?><score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
                    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note></measure></part></score-partwise>
                    """
                    try? Data(xml.utf8).write(to: folder.appendingPathComponent("page.musicxml"))
                }
                continuation.yield(ProcessOutputLine(stream: .standardOutput, text: "done"))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct AudiverisBridgeTests {
    private func makeReaderRoot() throws -> MusicReaderPaths {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bridge-\(UUID().uuidString)", isDirectory: true)
        let paths = MusicReaderPaths(root: root)
        try FileManager.default.createDirectory(at: paths.executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: paths.executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.executable.path)
        return paths
    }

    private func page() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString).png")
        try Data("png".utf8).write(to: url)
        return url
    }

    @Test func theRunIsBatchModeWithAnOutputFolder() {
        let args = AudiverisBridge.arguments(input: URL(fileURLWithPath: "/a/b.png"), outputFolder: URL(fileURLWithPath: "/out"))
        #expect(args == ["-batch", "-export", "-output", "/out", "--", "/a/b.png"])
    }

    @Test func aScoreTheReaderWritesIsImported() async throws {
        let paths = try makeReaderRoot(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let work = paths.root.appendingPathComponent("work")
        let bridge = AudiverisBridge(paths: paths, processRunner: WritingRunner(writeScore: true, hang: false))
        let score = try await bridge.recognize(input: try page(), workFolder: work)
        #expect(score.parts.first?.measures.first?.notes.first?.pitch == MusicPitch(step: .c, octave: 4))
    }

    @Test func aRunThatWritesNothingReportsItsOutput() async throws {
        let paths = try makeReaderRoot(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let bridge = AudiverisBridge(paths: paths, processRunner: WritingRunner(writeScore: false, hang: false))
        await #expect(throws: ScoreRecognitionError.noScoreProduced(detail: "done")) {
            try await bridge.recognize(input: try page(), workFolder: paths.root.appendingPathComponent("work"))
        }
    }

    @Test func aHungReaderIsStoppedAtTheTimeLimit() async throws {
        let paths = try makeReaderRoot(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let bridge = AudiverisBridge(paths: paths, processRunner: WritingRunner(writeScore: false, hang: true), timeoutSeconds: 0.3)
        await #expect(throws: ScoreRecognitionError.timedOut) {
            try await bridge.recognize(input: try page(), workFolder: paths.root.appendingPathComponent("work"))
        }
    }

    @Test func aMissingReaderOrUnsupportedFileIsRefusedBeforeRunning() async throws {
        let empty = MusicReaderPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID().uuidString)"))
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("w-\(UUID().uuidString)")
        await #expect(throws: ScoreRecognitionError.readerNotInstalled) {
            try await AudiverisBridge(paths: empty).recognize(input: try page(), workFolder: work)
        }
        await #expect(throws: ScoreRecognitionError.unsupportedInput("txt")) {
            try await AudiverisBridge(paths: empty).recognize(input: URL(fileURLWithPath: "/tmp/a.txt"), workFolder: work)
        }
    }

    @Test func compressedScoresAreChosenBeforePlainOnes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("find-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a"), withIntermediateDirectories: true)
        for name in ["a/x.xml", "a/x.mxl", "a/x.omr"] { try Data("x".utf8).write(to: folder.appendingPathComponent(name)) }
        #expect(AudiverisBridge.findScoreFile(in: folder)?.lastPathComponent == "x.mxl")
    }
}

// MARK: - Scan model

private struct StubEngine: ScoreRecognitionEngine {
    let result: Result<MusicScore, ScoreRecognitionError>
    func recognize(input: URL, workFolder: URL) async throws -> MusicScore { try result.get() }
}

@MainActor
struct ScanSheetMusicModelTests {
    private func installedReader() throws -> MusicReaderPaths {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("scan-model-\(UUID().uuidString)", isDirectory: true)
        let paths = MusicReaderPaths(root: root)
        try FileManager.default.createDirectory(at: paths.executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: paths.executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.executable.path)
        let record = MusicReaderInstallRecord(version: "5.11.0", license: "AGPL-3.0", installedAt: Date())
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: paths.installRecord)
        return paths
    }

    private func page() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString).png")
        try Data("png".utf8).write(to: url)
        return url
    }

    private func makeModel(paths: MusicReaderPaths, engine: StubEngine, store: WrittenScoreStore? = nil) -> ScanSheetMusicModel {
        ScanSheetMusicModel(
            installState: MusicReaderInstallState(paths: paths), installer: MusicReaderInstaller(paths: paths),
            resolver: MusicReaderReleaseResolver(fetcher: ReaderFeed(json: Data("nope".utf8)), architecture: .arm64),
            acceptance: MusicReaderLicenseAcceptanceStore(defaults: UserDefaults(suiteName: "ScanModelTests-\(UUID().uuidString)")!),
            engine: engine, store: store ?? WrittenScoreStore(directory: paths.root.appendingPathComponent("saved")),
            workFolder: paths.root.appendingPathComponent("work")
        )
    }

    private var badScore: MusicScore { score([measure(number: "1", notes: [note(start: 0, duration: 4)]), measure(number: "2", notes: [note(start: 0, duration: 4)])]) }

    @Test func aScanWithTheReaderInstalledEndsInReviewWithTheProblemsFound() async throws {
        let paths = try installedReader(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let model = makeModel(paths: paths, engine: StubEngine(result: .success(badScore)))
        await model.scan(try page())
        #expect(model.stage == .review)
        #expect(model.measuresNeedingALook == [1])
    }

    @Test func withoutTheReaderNothingIsDownloadedUntilThePersonAgrees() async throws {
        let empty = MusicReaderPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("scan-none-\(UUID().uuidString)", isDirectory: true))
        let model = makeModel(paths: empty, engine: StubEngine(result: .success(badScore)))
        await model.scan(try page())
        // The release lookup fails in this test (no network), which is reported rather than hidden.
        guard case .failed = model.stage else { Issue.record("expected a failure message"); return }
        model.reset()
        #expect(model.stage == .idle)
        #expect(!MusicReaderInstallState(paths: empty).isInstalled)
    }

    @Test func aReaderFailureBecomesAFriendlyMessage() async throws {
        let paths = try installedReader(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let timedOut = makeModel(paths: paths, engine: StubEngine(result: .failure(.timedOut)))
        await timedOut.scan(try page())
        guard case .failed(let message) = timedOut.stage else { Issue.record("expected failure"); return }
        #expect(!message.isEmpty)
        let nothing = makeModel(paths: paths, engine: StubEngine(result: .failure(.noScoreProduced(detail: ""))))
        await nothing.scan(try page())
        guard case .failed = nothing.stage else { Issue.record("expected failure"); return }
    }

    @Test func savingKeepsTheScoreAndACopyOfThePicture() async throws {
        let paths = try installedReader(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let model = makeModel(paths: paths, engine: StubEngine(result: .success(badScore)))
        await model.scan(try page())
        let url = try #require(model.save(badScore, named: "My scan"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: url.deletingPathExtension().appendingPathExtension("png").path))
    }

    @Test func declineLeavesEverythingAlone() async throws {
        let empty = MusicReaderPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("scan-decline-\(UUID().uuidString)", isDirectory: true))
        let model = makeModel(paths: empty, engine: StubEngine(result: .success(badScore)))
        await model.scan(try page())
        model.declineInstall()
        #expect(model.stage == .idle)
        #expect(!MusicReaderInstallState(paths: empty).isInstalled)
    }
}

struct ScanInputPreparerTests {
    @Test func formatsTheReaderKnowsArePassedOnUnchanged() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("prep-\(UUID().uuidString)")
        let png = URL(fileURLWithPath: "/tmp/a.png")
        #expect(try ScanInputPreparer.prepare(png, workFolder: work) == png)
        #expect(try ScanInputPreparer.prepare(URL(fileURLWithPath: "/tmp/b.PDF"), workFolder: work).lastPathComponent == "b.PDF")
    }

    @Test func otherFilesAreRefusedAndBrokenPicturesReported() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("prep-\(UUID().uuidString)")
        #expect(throws: ScanInputPreparer.PrepareError.unsupported("txt")) { try ScanInputPreparer.prepare(URL(fileURLWithPath: "/tmp/a.txt"), workFolder: work) }
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("broken-\(UUID().uuidString).heic")
        try Data("not a picture".utf8).write(to: broken)
        defer { try? FileManager.default.removeItem(at: broken) }
        #expect(throws: ScanInputPreparer.PrepareError.unreadablePicture) { try ScanInputPreparer.prepare(broken, workFolder: work) }
    }
}
