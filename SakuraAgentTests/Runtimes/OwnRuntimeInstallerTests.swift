import Testing
import Foundation
@testable import SakuraAgent

private let nodeIndex = """
[
 {"version":"v27.0.0-alpha.0.5.0","lts":false,"files":["osx-arm64-tar","osx-x64-tar"]},
 {"version":"v26.15.1","lts":"Lithium","files":["osx-arm64-tar","osx-x64-tar"]},
 {"version":"v26.15.0","lts":"Lithium","files":["osx-arm64-tar","osx-x64-tar"]},
 {"version":"v25.9.0","lts":false,"files":["osx-arm64-tar","osx-x64-tar"]},
 {"version":"v24.24.0","lts":"Krypton","files":["osx-arm64-tar","osx-x64-tar"]},
 {"version":"v22.1.0","lts":"Jod","files":["linux-x64"]}
]
""".data(using: .utf8)!

private let hashA = String(repeating: "a", count: 64)
private let hashB = String(repeating: "b", count: 64)

private let pythonRelease = """
{"tag_name":"20261215","assets":[
 {"name":"SHA256SUMS","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/SHA256SUMS"},
 {"name":"cpython-3.12.15+20261215-aarch64-apple-darwin-install_only.tar.gz","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.12.15+20261215-aarch64-apple-darwin-install_only.tar.gz"},
 {"name":"cpython-3.12.16+20261215-aarch64-apple-darwin-install_only.tar.gz","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.12.16+20261215-aarch64-apple-darwin-install_only.tar.gz"},
 {"name":"cpython-3.12.16+20261215-aarch64-apple-darwin-install_only_stripped.tar.gz","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/stripped"},
 {"name":"cpython-3.13.18+20261215-aarch64-apple-darwin-freethreaded-install_only.tar.gz","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/free"},
 {"name":"cpython-3.13.18+20261215-aarch64-apple-darwin-install_only.tar.gz","browser_download_url":"https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.13.18+20261215-aarch64-apple-darwin-install_only.tar.gz"}
]}
""".data(using: .utf8)!

struct RuntimeReleaseParserTests {
    @Test func nodeTakesTheNewestLTSAndSkipsPreReleasesAndOtherProcessors() {
        #expect(NodeReleaseParser.latestVersion(indexJSON: nodeIndex, major: nil, architecture: .arm64) == RuntimeVersion(major: 26, minor: 15, patch: 1))
    }

    @Test func nodeStaysInTheRequestedMajor() {
        #expect(NodeReleaseParser.latestVersion(indexJSON: nodeIndex, major: 24, architecture: .x64) == RuntimeVersion(major: 24, minor: 24, patch: 0))
        #expect(NodeReleaseParser.latestVersion(indexJSON: nodeIndex, major: 22, architecture: .arm64) == nil)
        #expect(NodeReleaseParser.latestVersion(indexJSON: Data("nope".utf8), major: nil, architecture: .arm64) == nil)
    }

    @Test func checksumListsAreReadByFileName() {
        let list = "\(hashA)  node-v1-darwin-arm64.tar.gz\n\(hashB)  node-v1-darwin-x64.tar.gz\nbad  other\n"
        #expect(ChecksumListParser.checksum(in: list, fileName: "node-v1-darwin-x64.tar.gz") == hashB)
        #expect(ChecksumListParser.checksum(in: list, fileName: "other") == nil)
        #expect(ChecksumListParser.checksum(in: list, fileName: "missing") == nil)
    }

    @Test func pythonTakesTheNewestPlainInstallBuildOfTheLine() {
        let build = PythonReleaseParser.latestBuild(releaseJSON: pythonRelease, minorLine: 12, architecture: .arm64)
        #expect(build?.version == RuntimeVersion(major: 3, minor: 12, patch: 16))
        #expect(build?.fileName == "cpython-3.12.16+20261215-aarch64-apple-darwin-install_only.tar.gz")
        #expect(PythonReleaseParser.latestBuild(releaseJSON: pythonRelease, minorLine: 13, architecture: .arm64)?.version.patch == 18)
        #expect(PythonReleaseParser.latestBuild(releaseJSON: pythonRelease, minorLine: 12, architecture: .x64) == nil)
        #expect(PythonReleaseParser.checksumListURL(releaseJSON: pythonRelease)?.lastPathComponent == "SHA256SUMS")
    }

    @Test func onlyThePublishersOwnHttpsAddressesAreAllowed() {
        #expect(RuntimeDownloadPolicy.isAllowed(URL(string: "https://nodejs.org/dist/v26.15.1/node-v26.15.1-darwin-arm64.tar.gz")!, for: .node))
        #expect(!RuntimeDownloadPolicy.isAllowed(URL(string: "http://nodejs.org/dist/v1/x.tar.gz")!, for: .node))
        #expect(!RuntimeDownloadPolicy.isAllowed(URL(string: "https://nodejs.org.evil.com/dist/x")!, for: .node))
        #expect(!RuntimeDownloadPolicy.isAllowed(URL(string: "https://github.com/astral-sh/python-build-standalone/releases/download/1/x")!, for: .node))
        #expect(RuntimeDownloadPolicy.isAllowed(URL(string: "https://github.com/astral-sh/python-build-standalone/releases/download/1/x")!, for: .python))
        #expect(!RuntimeDownloadPolicy.isAllowed(URL(string: "https://github.com/someone/else/releases/download/1/x")!, for: .python))
    }

    @Test func archivesThatEscapeTheirFolderAreUnsafe() {
        #expect(RuntimeArchiveSafety.isSafe(entryPaths: ["python/", "python/bin/python3"]))
        #expect(!RuntimeArchiveSafety.isSafe(entryPaths: ["python/../../evil"]))
        #expect(!RuntimeArchiveSafety.isSafe(entryPaths: ["/etc/passwd"]))
        #expect(!RuntimeArchiveSafety.isSafe(entryPaths: []))
    }
}

/// Answers each address with canned bytes and remembers what was asked.
private final class FakeFeed: RuntimeFeedFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: Data]
    private(set) var requested: [String] = []
    init(_ answers: [String: Data]) { self.answers = answers }
    func data(from url: URL) async throws -> Data {
        lock.lock(); requested.append(url.absoluteString); lock.unlock()
        guard let data = answers[url.absoluteString] else { throw RuntimeDownloadError.feedUnreadable }
        return data
    }
    var requestCount: Int { lock.lock(); defer { lock.unlock() }; return requested.count }
}

struct RuntimeReleaseResolverTests {
    @Test func aNodeReleaseCarriesItsPublishedChecksum() async throws {
        let sums = "\(hashA)  node-v26.15.1-darwin-arm64.tar.gz\n"
        let feed = FakeFeed([
            OfficialRuntimeReleaseResolver.nodeIndexURL.absoluteString: nodeIndex,
            "https://nodejs.org/dist/v26.15.1/SHASUMS256.txt": Data(sums.utf8),
        ])
        let release = try await OfficialRuntimeReleaseResolver(fetcher: feed, architecture: .arm64).latestRelease(for: .node, line: nil)
        #expect(release.version == RuntimeVersion(major: 26, minor: 15, patch: 1))
        #expect(release.sha256 == hashA)
        #expect(release.downloadURL.absoluteString == "https://nodejs.org/dist/v26.15.1/node-v26.15.1-darwin-arm64.tar.gz")
    }

    @Test func aMissingChecksumStopsTheDownload() async {
        let feed = FakeFeed([
            OfficialRuntimeReleaseResolver.nodeIndexURL.absoluteString: nodeIndex,
            "https://nodejs.org/dist/v26.15.1/SHASUMS256.txt": Data("nothing useful".utf8),
        ])
        await #expect(throws: RuntimeDownloadError.checksumMissing) {
            try await OfficialRuntimeReleaseResolver(fetcher: feed, architecture: .arm64).latestRelease(for: .node, line: nil)
        }
    }

    @Test func aPythonReleaseUsesTheDefaultLineAndItsChecksum() async throws {
        let name = "cpython-3.12.16+20261215-aarch64-apple-darwin-install_only.tar.gz"
        let feed = FakeFeed([
            OfficialRuntimeReleaseResolver.pythonLatestReleaseURL.absoluteString: pythonRelease,
            "https://github.com/astral-sh/python-build-standalone/releases/download/20261215/SHA256SUMS": Data("\(hashB)  \(name)\n".utf8),
        ])
        let release = try await OfficialRuntimeReleaseResolver(fetcher: feed, architecture: .arm64).latestRelease(for: .python, line: nil)
        #expect(release.version == RuntimeVersion(major: 3, minor: 12, patch: 16))
        #expect(release.sha256 == hashB)
    }
}

/// Fakes for the installer: the download writes known bytes, the tools pretend to list and unpack.
private struct FakeDownloader: EmbeddedOllamaArchiveDownloading {
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID().uuidString).tgz")
        try Data("archive".utf8).write(to: file)
        progress(1)
        return file
    }
}

private struct FakeTools: RuntimeArchiveTooling {
    var hash = hashA
    var entries = ["node/", "node/bin/node"]
    var programName = "node"
    func sha256(of file: URL) throws -> String { hash }
    func entryPaths(of archive: URL) async throws -> [String] { entries }
    func extract(archive: URL, into directory: URL) async throws {
        let bin = directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: bin.appendingPathComponent(programName))
    }
}

private struct FakeVersionRunner: ProcessRunner {
    let line: String
    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { continuation in
            continuation.yield(ProcessOutputLine(stream: .standardOutput, text: line))
            continuation.finish()
        }
    }
}

struct OwnRuntimeInstallerTests {
    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("runtime-test-\(UUID().uuidString)", isDirectory: true)
    }

    private func release(sha: String = hashA, url: String = "https://nodejs.org/dist/v26.15.1/node-v26.15.1-darwin-arm64.tar.gz") -> RuntimeRelease {
        RuntimeRelease(kind: .node, version: RuntimeVersion(major: 26, minor: 15, patch: 1), downloadURL: URL(string: url)!, sha256: sha)
    }

    private func installer(root: URL, tools: FakeTools = FakeTools(), versionLine: String = "v26.15.1", space: Bool = true) -> OwnRuntimeInstaller {
        OwnRuntimeInstaller(
            paths: RuntimeOwnCopyPaths(root: root), downloader: FakeDownloader(), tools: tools,
            validator: RuntimeLocationValidator(processRunner: FakeVersionRunner(line: versionLine)),
            hasSufficientDiskSpace: { space }
        )
    }

    @Test func aGoodDownloadIsInstalledAndItsVersionRecorded() async throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let subject = installer(root: root)
        let version = try await subject.install(release())
        #expect(version == RuntimeVersion(major: 26, minor: 15, patch: 1))
        #expect(FileManager.default.isExecutableFile(atPath: RuntimeOwnCopyPaths(root: root).executableURL(for: .node).path))
        #expect(subject.installedVersion(of: .node) == version)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("node.partial").path))
    }

    @Test func aWrongChecksumInstallsNothing() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.checksumMismatch) {
            try await installer(root: root).install(release(sha: hashB))
        }
        #expect(!FileManager.default.fileExists(atPath: RuntimeOwnCopyPaths(root: root).directory(for: .node).path))
    }

    @Test func anUnsafeArchiveIsRejectedBeforeUnpacking() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.unsafeArchive) {
            try await installer(root: root, tools: FakeTools(entries: ["node/../../evil"])).install(release())
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("node.partial").path))
    }

    @Test func anArchiveWithoutTheProgramIsRejected() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.programMissingFromArchive) {
            try await installer(root: root, tools: FakeTools(programName: "other")).install(release())
        }
    }

    @Test func aProgramThatIsTooOldIsRejectedAndTheOldCopyKept() async throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let good = installer(root: root)
        try await good.install(release())
        await #expect(throws: RuntimeDownloadError.self) {
            try await installer(root: root, versionLine: "v10.0.0").install(release())
        }
        #expect(good.installedVersion(of: .node) == RuntimeVersion(major: 26, minor: 15, patch: 1))
        #expect(FileManager.default.isExecutableFile(atPath: RuntimeOwnCopyPaths(root: root).executableURL(for: .node).path))
    }

    @Test func aForeignAddressOrFullDiskStopsBeforeDownloading() async {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: RuntimeDownloadError.unsafeDownloadAddress) {
            try await installer(root: root).install(release(url: "https://example.com/node.tar.gz"))
        }
        await #expect(throws: RuntimeDownloadError.notEnoughDiskSpace) {
            try await installer(root: root, space: false).install(release())
        }
    }

    @Test func removingTheOwnCopyLeavesNothingBehind() async throws {
        let root = makeRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let subject = installer(root: root)
        try await subject.install(release())
        try subject.remove(.node)
        #expect(subject.installedVersion(of: .node) == nil)
    }
}

struct RuntimeUpdateCheckerTests {
    private func makeChecker(choice: RuntimeSource?, installed: Bool, feed: FakeFeed) async throws -> RuntimeUpdateChecker {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("update-test-\(UUID().uuidString)", isDirectory: true)
        let store = RuntimeSourceChoiceStore(defaults: UserDefaults(suiteName: "RuntimeUpdateCheckerTests-\(UUID().uuidString)")!)
        if let choice { store.setChoice(choice, for: .node) }
        let installer = OwnRuntimeInstaller(
            paths: RuntimeOwnCopyPaths(root: root), downloader: FakeDownloader(), tools: FakeTools(),
            validator: RuntimeLocationValidator(processRunner: FakeVersionRunner(line: "v26.15.0")), hasSufficientDiskSpace: { true }
        )
        if installed {
            try await installer.install(RuntimeRelease(kind: .node, version: RuntimeVersion(major: 26, minor: 15, patch: 0),
                downloadURL: URL(string: "https://nodejs.org/dist/v26.15.0/x.tar.gz")!, sha256: hashA))
        }
        return RuntimeUpdateChecker(choiceStore: store, installer: installer, resolver: OfficialRuntimeReleaseResolver(fetcher: feed, architecture: .arm64))
    }

    private func nodeFeed() -> FakeFeed {
        FakeFeed([
            OfficialRuntimeReleaseResolver.nodeIndexURL.absoluteString: nodeIndex,
            "https://nodejs.org/dist/v26.15.1/SHASUMS256.txt": Data("\(hashA)  node-v26.15.1-darwin-arm64.tar.gz\n".utf8),
        ])
    }

    @Test func aNewerPatchOfTheInstalledLineIsOffered() async throws {
        let feed = nodeFeed()
        let checker = try await makeChecker(choice: .ownCopy, installed: true, feed: feed)
        #expect(await checker.availableUpdate(for: .node)?.version == RuntimeVersion(major: 26, minor: 15, patch: 1))
    }

    @Test func theSystemAChosenLocationOrNoChoiceMakesNoRequestAtAll() async throws {
        for choice: RuntimeSource? in [.system, .chosenLocation(path: "/x/node"), nil] {
            let feed = nodeFeed()
            let checker = try await makeChecker(choice: choice, installed: true, feed: feed)
            #expect(await checker.availableUpdate(for: .node) == nil)
            #expect(feed.requestCount == 0)
        }
    }

    @Test func anOwnCopyChoiceWithNothingInstalledMakesNoRequest() async throws {
        let feed = nodeFeed()
        let checker = try await makeChecker(choice: .ownCopy, installed: false, feed: feed)
        #expect(await checker.availableUpdate(for: .node) == nil)
        #expect(feed.requestCount == 0)
    }
}
