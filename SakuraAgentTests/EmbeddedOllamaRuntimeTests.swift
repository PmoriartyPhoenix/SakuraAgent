import Testing
import Foundation
@testable import SakuraAgent

private final class FakeServerHandle: OllamaServerProcessHandle, @unchecked Sendable {
    private let lock = NSLock()
    private var running = true
    private(set) var terminated = false
    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }
    func terminateAndWait(timeout: TimeInterval) { lock.lock(); running = false; terminated = true; lock.unlock() }
    func exit() { lock.lock(); running = false; lock.unlock() }
}

private final class FakeLauncher: OllamaServerProcessLaunching, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var launches: [(program: URL, environment: [String: String])] = []
    let handle = FakeServerHandle()
    var exitImmediately = false
    func launch(program: URL, environment: [String: String], logFile: URL) throws -> any OllamaServerProcessHandle {
        lock.lock(); launches.append((program, environment)); lock.unlock()
        if exitImmediately { handle.exit() }
        return handle
    }
}

private struct FakeFetcher: EmbeddedOllamaReleaseFetching {
    var release: EmbeddedOllamaRelease?
    func latestRelease() async -> EmbeddedOllamaRelease? { release }
}

private final class ReadyAfter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    let succeedOnCall: Int
    init(_ succeedOnCall: Int) { self.succeedOnCall = succeedOnCall }
    func probe() -> Bool { lock.lock(); defer { lock.unlock() }; calls += 1; return calls >= succeedOnCall }
}

@MainActor
struct EmbeddedOllamaRuntimeTests {
    private func makeRuntime(
        installedVersion: String? = "1.0.0",
        latest: EmbeddedOllamaRelease? = nil,
        launcher: FakeLauncher = FakeLauncher(),
        readyOnCall: Int = 2,
        sharedModelsPath: String = "shared"
    ) throws -> (EmbeddedOllamaRuntime, EmbeddedOllamaPaths, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-runtime-\(UUID().uuidString)", isDirectory: true)
        let paths = EmbeddedOllamaPaths(root: root, userID: 501, chosenPort: nil, sharedModelsDirectory: root.appendingPathComponent(sharedModelsPath), legacyUserModelsDirectory: root.appendingPathComponent("legacy"))
        if let installedVersion {
            try FileManager.default.createDirectory(at: paths.versionDirectory(installedVersion), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: paths.binaryURL(version: installedVersion).path, contents: Data("x".utf8), attributes: [.posixPermissions: 0o755])
            try installedVersion.write(to: paths.currentVersionFile, atomically: true, encoding: .utf8)
        }
        let ready = ReadyAfter(readyOnCall)
        let runtime = EmbeddedOllamaRuntime(
            paths: paths,
            releaseFetcher: FakeFetcher(release: latest),
            launcher: launcher,
            readinessProbe: { ready.probe() },
            readinessAttempts: 3,
            readinessInterval: .milliseconds(1)
        )
        return (runtime, paths, root)
    }

    @Test func reportsInstalledStateFromDisk() throws {
        let (installed, _, root1) = try makeRuntime()
        let (missing, _, root2) = try makeRuntime(installedVersion: nil)
        defer { try? FileManager.default.removeItem(at: root1); try? FileManager.default.removeItem(at: root2) }
        #expect(installed.isInstalled && installed.installedVersion == "1.0.0")
        #expect(!missing.isInstalled)
        #expect(installed.managesServerProcess)
    }

    @Test func startLaunchesWithOnlyTheChosenEnvironment() async throws {
        let launcher = FakeLauncher()
        let (runtime, paths, root) = try makeRuntime(launcher: launcher)
        defer { try? FileManager.default.removeItem(at: root) }

        try await runtime.start()

        #expect(launcher.launches.count == 1)
        let environment = launcher.launches[0].environment
        #expect(environment["OLLAMA_HOST"] == "127.0.0.1:40501")
        #expect(environment["OLLAMA_MODELS"] == paths.sharedModelsDirectory.path)
        #expect(Set(environment.keys) == ["HOME", "PATH", "TMPDIR", "OLLAMA_HOST", "OLLAMA_MODELS"])
        #expect(launcher.launches[0].program == paths.binaryURL(version: "1.0.0"))
        #expect(runtime.isServerRunning)
    }

    @Test func theServerUsesTheUsersOwnModelsFolderWhenTheSharedOneCannotBeWritten() async throws {
        let launcher = FakeLauncher()
        // The shared folder sits in its own parent, so locking that parent leaves the user's own folder writable.
        let (runtime, paths, root) = try makeRuntime(launcher: launcher, sharedModelsPath: "elsewhere/Models")
        let shareParent = paths.sharedModelsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: shareParent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shareParent.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shareParent.path)
            try? FileManager.default.removeItem(at: root)
        }

        try await runtime.start()

        #expect(launcher.launches[0].environment["OLLAMA_MODELS"] == paths.privateModelsDirectory.path)
        #expect(runtime.isServerRunning)
    }

    @Test func startReusesAServerAlreadyAnsweringOnThePort() async throws {
        let launcher = FakeLauncher()
        let (runtime, _, root) = try makeRuntime(launcher: launcher, readyOnCall: 1)
        defer { try? FileManager.default.removeItem(at: root) }

        try await runtime.start()

        #expect(launcher.launches.isEmpty)
        #expect(runtime.isServerRunning)
    }

    @Test func startFailsWhenNothingIsInstalled() async throws {
        let (runtime, _, root) = try makeRuntime(installedVersion: nil)
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: OllamaRuntimeError.self) { try await runtime.start() }
    }

    @Test func startFailsAndStopsTheProcessWhenItNeverAnswers() async throws {
        let launcher = FakeLauncher()
        let (runtime, _, root) = try makeRuntime(launcher: launcher, readyOnCall: 1000)
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: OllamaRuntimeError.serverDidNotBecomeReady) { try await runtime.start() }

        #expect(launcher.handle.terminated)
        #expect(!runtime.isServerRunning)
    }

    @Test func startGivesUpEarlyWhenTheProcessExits() async throws {
        let launcher = FakeLauncher()
        launcher.exitImmediately = true
        let (runtime, _, root) = try makeRuntime(launcher: launcher, readyOnCall: 1000)
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: OllamaRuntimeError.serverDidNotBecomeReady) { try await runtime.start() }
    }

    @Test func stopTerminatesOnlyAServerThisRuntimeLaunched() async throws {
        let launcher = FakeLauncher()
        let (runtime, _, root) = try makeRuntime(launcher: launcher)
        defer { try? FileManager.default.removeItem(at: root) }
        try await runtime.start()

        runtime.stopSynchronously()

        #expect(launcher.handle.terminated)
        #expect(!runtime.isServerRunning)
    }

    @Test func updateIsAvailableOnlyForANewerRelease() async throws {
        let newer = EmbeddedOllamaRelease(version: "1.1.0", downloadURL: URL(string: "https://example.com/a")!, sha256: "x")
        let (outdated, _, root1) = try makeRuntime(latest: newer)
        let (current, _, root2) = try makeRuntime(latest: EmbeddedOllamaRelease(version: "1.0.0", downloadURL: newer.downloadURL, sha256: "x"))
        let (offline, _, root3) = try makeRuntime(latest: nil)
        defer { [root1, root2, root3].forEach { try? FileManager.default.removeItem(at: $0) } }

        #expect(await outdated.isUpdateAvailable())
        #expect(outdated.latestAvailableVersion == "1.1.0")
        #expect(await !current.isUpdateAvailable())
        #expect(await !offline.isUpdateAvailable())
    }

    @Test func updateFailsClearlyWhenNoReleaseCanBeFound() async throws {
        let (runtime, _, root) = try makeRuntime(latest: nil)
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: OllamaRuntimeError.noReleaseAvailable) { try await runtime.updateToLatest { _ in } }
    }

    @Test func externalRuntimeNeverManagesAnything() async {
        let runtime = ExternalOllamaRuntime()
        #expect(!runtime.managesServerProcess)
        #expect(runtime.isInstalled)
        #expect(await !runtime.isUpdateAvailable())
        await #expect(throws: OllamaRuntimeError.externalServerNotManaged) { try await runtime.start() }
        try? await runtime.install { _ in }
        try? await runtime.updateToLatest { _ in }
        runtime.stopSynchronously()
    }

    @Test func errorsHaveReadableDescriptions() {
        let errors: [any LocalizedError] = [
            OllamaRuntimeError.externalServerNotManaged, OllamaRuntimeError.noReleaseAvailable,
            OllamaRuntimeError.serverDidNotBecomeReady, OllamaRuntimeError.launchFailed("why"),
            EmbeddedOllamaInstallError.notEnoughDiskSpace, EmbeddedOllamaInstallError.checksumMismatch,
            EmbeddedOllamaInstallError.programMissingFromArchive, EmbeddedOllamaInstallError.signatureInvalid,
        ]
        for error in errors { #expect(error.errorDescription?.isEmpty == false) }
    }
}

struct SharedModelsFolderPreparerTests {
    private func makePaths() -> (EmbeddedOllamaPaths, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-shared-\(UUID().uuidString)", isDirectory: true)
        return (EmbeddedOllamaPaths(root: root, userID: 501, chosenPort: nil, sharedModelsDirectory: root.appendingPathComponent("share/Models"), legacyUserModelsDirectory: root.appendingPathComponent("legacy/models")), root)
    }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    @Test func createsAGroupWritableFolder() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try SharedModelsFolderPreparer(paths: paths).prepare()
        let second = try SharedModelsFolderPreparer(paths: paths).prepare()

        #expect(first == .init(createdFolder: true, clonedFileCount: 0, modelsDirectory: paths.sharedModelsDirectory, isUsingPrivateFolder: false))
        #expect(second == .init(createdFolder: false, clonedFileCount: 0, modelsDirectory: paths.sharedModelsDirectory, isUsingPrivateFolder: false))
        let permissions = try FileManager.default.attributesOfItem(atPath: paths.sharedModelsDirectory.path)[.posixPermissions] as? Int
        #expect(permissions == 0o775)
    }

    @Test func anUnwritableSharedFolderFallsBackToTheUsersOwnFolderFilledFromTheOthers() throws {
        let (paths, root) = makePaths()
        // The shared folder's parent belongs to nobody who lets this account in, so "Models" can't be created.
        let shareParent = paths.sharedModelsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: shareParent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shareParent.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shareParent.path)
            try? FileManager.default.removeItem(at: root)
        }
        try write("weights", to: paths.legacyUserModelsDirectory.appendingPathComponent("blobs/sha256-abc"))
        try write("manifest", to: paths.legacyUserModelsDirectory.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b"))

        let result = try SharedModelsFolderPreparer(paths: paths).prepare()

        #expect(result.isUsingPrivateFolder)
        #expect(result.modelsDirectory == paths.privateModelsDirectory)
        #expect(result.clonedFileCount == 2)
        #expect(try String(contentsOf: paths.privateModelsDirectory.appendingPathComponent("blobs/sha256-abc"), encoding: .utf8) == "weights")
        #expect(FileManager.default.fileExists(atPath: paths.privateModelsDirectory.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b").path))
        // Nothing was removed from where the models came from.
        #expect(FileManager.default.fileExists(atPath: paths.legacyUserModelsDirectory.appendingPathComponent("blobs/sha256-abc").path))
    }

    @Test func aDownloadedCopyIsReplacedByACloneOnceTheSharedFolderHasTheSameModel() throws {
        let (paths, root) = makePaths()
        let shareParent = paths.sharedModelsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: shareParent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shareParent.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shareParent.path)
            try? FileManager.default.removeItem(at: root)
        }
        // The user downloaded this blob themselves; the standalone Ollama later got the same one.
        let downloaded = paths.privateModelsDirectory.appendingPathComponent("blobs/sha256-abc")
        try write("weights", to: downloaded)
        try write("weights", to: paths.legacyUserModelsDirectory.appendingPathComponent("blobs/sha256-abc"))
        let inodeBefore = try FileManager.default.attributesOfItem(atPath: downloaded.path)[.systemFileNumber] as? Int

        try SharedModelsFolderPreparer(paths: paths).prepare()

        let inodeAfter = try FileManager.default.attributesOfItem(atPath: downloaded.path)[.systemFileNumber] as? Int
        #expect(inodeAfter != inodeBefore)
        #expect(try String(contentsOf: downloaded, encoding: .utf8) == "weights")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: downloaded.deletingLastPathComponent().path)
        #expect(leftovers == ["sha256-abc"])
    }

    @Test func clonesModelsFromTheStandaloneFolderWithoutMovingThem() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = paths.legacyUserModelsDirectory
        try write("weights", to: legacy.appendingPathComponent("blobs/sha256-abc"))
        try write("manifest", to: legacy.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b"))

        let result = try SharedModelsFolderPreparer(paths: paths).prepare()

        #expect(result.clonedFileCount == 2)
        let shared = paths.sharedModelsDirectory
        #expect(FileManager.default.fileExists(atPath: shared.appendingPathComponent("blobs/sha256-abc").path))
        #expect(FileManager.default.fileExists(atPath: shared.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b").path))
        #expect(FileManager.default.fileExists(atPath: legacy.appendingPathComponent("blobs/sha256-abc").path))
        let folderPermissions = try FileManager.default.attributesOfItem(atPath: shared.appendingPathComponent("blobs").path)[.posixPermissions] as? Int
        #expect(folderPermissions == 0o775)
    }

    @Test func everyLaunchPicksUpModelsDownloadedSinceTheLast() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = paths.legacyUserModelsDirectory
        try write("one", to: legacy.appendingPathComponent("blobs/sha256-one"))
        let preparer = SharedModelsFolderPreparer(paths: paths)
        #expect(try preparer.prepare().clonedFileCount == 1)
        #expect(try preparer.prepare().clonedFileCount == 0) // nothing new

        try write("two", to: legacy.appendingPathComponent("blobs/sha256-two"))
        try write("manifest", to: legacy.appendingPathComponent("manifests/registry.ollama.ai/library/new/latest"))

        #expect(try preparer.prepare().clonedFileCount == 2)
        #expect(FileManager.default.fileExists(atPath: paths.sharedModelsDirectory.appendingPathComponent("blobs/sha256-two").path))
    }

    @Test func aNewerManifestReplacesAnOlderSharedOne() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacyManifest = paths.legacyUserModelsDirectory.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b")
        let sharedManifest = paths.sharedModelsDirectory.appendingPathComponent("manifests/registry.ollama.ai/library/qwen3/8b")
        try write("old", to: sharedManifest)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: sharedManifest.path)
        try write("new", to: legacyManifest)

        let result = try SharedModelsFolderPreparer(paths: paths).prepare()

        #expect(result.clonedFileCount == 1)
        #expect(try String(contentsOf: sharedManifest, encoding: .utf8) == "new")
    }

    @Test func neverOverwritesOrDeletesWhatTheSharedFolderAlreadyHas() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("shared-copy", to: paths.sharedModelsDirectory.appendingPathComponent("blobs/sha256-x"))
        try write("only-shared", to: paths.sharedModelsDirectory.appendingPathComponent("blobs/sha256-only"))
        try write("legacy-copy", to: paths.legacyUserModelsDirectory.appendingPathComponent("blobs/sha256-x"))

        let result = try SharedModelsFolderPreparer(paths: paths).prepare()

        #expect(result.clonedFileCount == 0)
        #expect(try String(contentsOf: paths.sharedModelsDirectory.appendingPathComponent("blobs/sha256-x"), encoding: .utf8) == "shared-copy")
        #expect(FileManager.default.fileExists(atPath: paths.sharedModelsDirectory.appendingPathComponent("blobs/sha256-only").path))
    }
}
