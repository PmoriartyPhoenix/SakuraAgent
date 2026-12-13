import Testing
import Foundation
@testable import SakuraAgent

private struct FakeDownloader: EmbeddedOllamaArchiveDownloading {
    var fraction: [Double] = [0.5, 1.0]
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        for value in fraction { progress(value) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID().uuidString).tgz")
        try Data("archive".utf8).write(to: file)
        return file
    }
}

private struct FakeTools: EmbeddedOllamaArchiveTooling {
    var checksum = "good"
    var includesProgram = true
    var signatureValid = true
    func sha256(of file: URL) throws -> String { checksum }
    func extract(archive: URL, into directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if includesProgram { try Data("program".utf8).write(to: directory.appendingPathComponent("ollama")) }
    }
    func verifyCodeSignature(of program: URL) async throws {
        if !signatureValid { throw EmbeddedOllamaArchiveToolError.toolFailed(tool: "codesign", status: 1) }
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []
    private var storedProgress: [Double] = []
    func add(_ event: OllamaInstallEvent) {
        lock.lock(); defer { lock.unlock() }
        switch event {
        case .message(let line): storage.append(line)
        case .progress(let fraction): storedProgress.append(fraction)
        }
    }
    var lines: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    var progress: [Double] { lock.lock(); defer { lock.unlock() }; return storedProgress }
}

struct EmbeddedOllamaInstallerTests {
    private let release = EmbeddedOllamaRelease(version: "2.0.0", downloadURL: URL(string: "https://example.com/o.tgz")!, sha256: "GOOD")

    private func makeInstaller(tools: FakeTools = FakeTools(), diskSpace: Bool = true) -> (EmbeddedOllamaInstaller, EmbeddedOllamaPaths, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-installer-\(UUID().uuidString)", isDirectory: true)
        let paths = EmbeddedOllamaPaths(root: root, userID: 501, chosenPort: nil, sharedModelsDirectory: root.appendingPathComponent("shared"), legacyUserModelsDirectory: root.appendingPathComponent("legacy"))
        return (EmbeddedOllamaInstaller(paths: paths, downloader: FakeDownloader(), tools: tools, hasSufficientDiskSpace: { diskSpace }), paths, root)
    }

    @Test func installsAVerifiedReleaseAndMakesItCurrent() async throws {
        let (installer, paths, root) = makeInstaller()
        defer { try? FileManager.default.removeItem(at: root) }
        let collector = LineCollector()

        try await installer.install(release) { collector.add($0) }

        #expect(paths.installedVersion == "2.0.0")
        #expect(FileManager.default.isExecutableFile(atPath: paths.binaryURL(version: "2.0.0").path))
        #expect(!collector.lines.isEmpty)
        // Real progress only ever moves forward and finishes at 100%.
        #expect(collector.progress == collector.progress.sorted())
        #expect(collector.progress.last == 1)
        #expect(collector.progress.contains { $0 > 0 && $0 < 0.9 })
    }

    @Test func rejectsAChecksumMismatchAndInstallsNothing() async throws {
        let (installer, paths, root) = makeInstaller(tools: FakeTools(checksum: "evil"))
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: EmbeddedOllamaInstallError.checksumMismatch) {
            try await installer.install(release) { _ in }
        }
        #expect(paths.installedVersion == nil)
    }

    @Test func rejectsAnInvalidSignatureAndCleansUp() async throws {
        let (installer, paths, root) = makeInstaller(tools: FakeTools(checksum: "good", signatureValid: false))
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: EmbeddedOllamaInstallError.signatureInvalid) {
            try await installer.install(release) { _ in }
        }
        #expect(paths.installedVersion == nil)
        #expect(!FileManager.default.fileExists(atPath: paths.versionsDirectory.appendingPathComponent("2.0.0.partial").path))
    }

    @Test func rejectsAnArchiveWithoutTheProgram() async throws {
        let (installer, _, root) = makeInstaller(tools: FakeTools(checksum: "good", includesProgram: false))
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: EmbeddedOllamaInstallError.programMissingFromArchive) {
            try await installer.install(release) { _ in }
        }
    }

    @Test func refusesToStartWithoutDiskSpace() async {
        let (installer, _, root) = makeInstaller(diskSpace: false)
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: EmbeddedOllamaInstallError.notEnoughDiskSpace) {
            try await installer.install(release) { _ in }
        }
    }

    @Test func aFailedUpdateLeavesThePreviousVersionWorking() async throws {
        let (goodInstaller, paths, root) = makeInstaller()
        defer { try? FileManager.default.removeItem(at: root) }
        try await goodInstaller.install(release) { _ in }
        let badInstaller = EmbeddedOllamaInstaller(paths: paths, downloader: FakeDownloader(), tools: FakeTools(checksum: "evil"), hasSufficientDiskSpace: { true })
        let newer = EmbeddedOllamaRelease(version: "3.0.0", downloadURL: release.downloadURL, sha256: "GOOD")

        await #expect(throws: EmbeddedOllamaInstallError.checksumMismatch) {
            try await badInstaller.install(newer) { _ in }
        }

        #expect(paths.installedVersion == "2.0.0")
    }

    @Test func installingANewerVersionRemovesTheOldOne() async throws {
        let (installer, paths, root) = makeInstaller()
        defer { try? FileManager.default.removeItem(at: root) }
        try await installer.install(release) { _ in }

        try await installer.install(EmbeddedOllamaRelease(version: "3.0.0", downloadURL: release.downloadURL, sha256: "GOOD")) { _ in }

        #expect(paths.installedVersion == "3.0.0")
        #expect(!FileManager.default.fileExists(atPath: paths.versionDirectory("2.0.0").path))
    }

    @Test func realToolsComputeASha256() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sha-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try SystemEmbeddedOllamaArchiveTools().sha256(of: file) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
