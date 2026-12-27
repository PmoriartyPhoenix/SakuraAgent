import Testing
import Foundation
@testable import SakuraAgent

private struct StubResolver: RuntimeReleaseResolving {
    let release: RuntimeRelease
    func latestRelease(for kind: RuntimeKind, line: Int?) async throws -> RuntimeRelease { release }
}

private struct NoDownload: EmbeddedOllamaArchiveDownloading {
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("m-\(UUID().uuidString).tgz")
        try Data("x".utf8).write(to: file)
        return file
    }
}

private struct StubTools: RuntimeArchiveTooling {
    let hash: String
    func sha256(of file: URL) throws -> String { hash }
    func entryPaths(of archive: URL) async throws -> [String] { ["python/", "python/bin/python3"] }
    func extract(archive: URL, into directory: URL) async throws {
        let bin = directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: bin.appendingPathComponent("python3"))
    }
}

private struct VersionRunner: ProcessRunner {
    let line: String
    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { c in c.yield(ProcessOutputLine(stream: .standardOutput, text: line)); c.finish() }
    }
}

private final class ResetCounter: @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    func bump() { lock.lock(); n += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return n }
}

@MainActor
struct RuntimeSettingsModelTests {
    private let hash = String(repeating: "c", count: 64)

    private func makeModel(existing: Set<String> = [], store: RuntimeSourceChoiceStore? = nil, resets: ResetCounter = ResetCounter(), runnerLine: String = "Python 3.12.1") -> (RuntimeSettingsModel, RuntimeSourceChoiceStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("settings-model-\(UUID().uuidString)", isDirectory: true)
        let choices = store ?? RuntimeSourceChoiceStore(defaults: UserDefaults(suiteName: "RuntimeSettingsModelTests-\(UUID().uuidString)")!)
        let paths = RuntimeOwnCopyPaths(root: root)
        let installer = OwnRuntimeInstaller(paths: paths, downloader: NoDownload(), tools: StubTools(hash: hash),
            validator: RuntimeLocationValidator(processRunner: VersionRunner(line: runnerLine)), hasSufficientDiskSpace: { true })
        let release = RuntimeRelease(kind: .python, version: RuntimeVersion(major: 3, minor: 12, patch: 1),
            downloadURL: URL(string: "https://github.com/astral-sh/python-build-standalone/releases/download/1/x.tar.gz")!, sha256: hash)
        let resolver = StubResolver(release: release)
        let model = RuntimeSettingsModel(
            choiceStore: choices,
            locator: RuntimeLocator(choiceStore: choices, ownCopyPaths: paths, isExecutable: { existing.contains($0) || FileManager.default.isExecutableFile(atPath: $0) }),
            installer: installer, resolver: resolver,
            validator: RuntimeLocationValidator(processRunner: VersionRunner(line: runnerLine)),
            updateChecker: RuntimeUpdateChecker(choiceStore: choices, installer: installer, resolver: resolver),
            systemCandidates: [.node: ["/fake/node"], .python: ["/fake/python3"]],
            resetPythonEnvironments: { resets.bump() }
        )
        return (model, choices, root)
    }

    @Test func nothingChosenAndNothingFoundShowsNotChosen() {
        let (model, choices, _) = makeModel()
        #expect(model.row(for: .node)?.status == .notChosen)
        #expect(choices.choice(for: .node) == nil)
    }

    @Test func aWorkingInstallIsRecordedAsSystemWithoutAsking() {
        let (model, choices, _) = makeModel(existing: ["/fake/node"])
        #expect(choices.choice(for: .node) == .system)
        #expect(model.row(for: .node)?.status == .ready)
        #expect(model.row(for: .python)?.status == .notChosen)
    }

    @Test func aMissingChosenCopyIsReportedNotReplaced() {
        let (_, choices, _) = makeModel()
        choices.setChoice(.chosenLocation(path: "/gone/node"), for: .node)
        let (model, _, _) = makeModel(existing: ["/fake/node"], store: choices)
        #expect(model.row(for: .node)?.status == .missing)
        #expect(choices.choice(for: .node) == .chosenLocation(path: "/gone/node"))
    }

    @Test func installingTheOwnCopyMakesItTheChoiceOnlyOnSuccess() async {
        let (model, choices, root) = makeModel()
        defer { try? FileManager.default.removeItem(at: root) }
        await model.installOwnCopy(.python)
        #expect(choices.choice(for: .python) == .ownCopy)
        #expect(model.row(for: .python)?.status == .ready)
        #expect(model.row(for: .python)?.version == "3.12.1")
    }

    @Test func aFailedInstallLeavesTheChoiceAlone() async {
        let (model, choices, root) = makeModel(runnerLine: "Python 3.8.0")
        defer { try? FileManager.default.removeItem(at: root) }
        await model.installOwnCopy(.python)
        #expect(choices.choice(for: .python) == nil)
        #expect(model.messages[.python]?.isEmpty == false)
    }

    @Test func changingPythonAsksFirstAndRebuildsTheEnvironmentsOnlyThen() async {
        let resets = ResetCounter()
        let (model, choices, root) = makeModel(resets: resets)
        defer { try? FileManager.default.removeItem(at: root) }
        // The first choice has nothing to rebuild from, so no question and no reset.
        #expect(!model.needsConfirmation(changing: .python, to: .ownCopy))
        await model.installOwnCopy(.python)
        #expect(resets.count == 0)
        // A later change to a different source asks, and resets once it is applied.
        #expect(model.needsConfirmation(changing: .python, to: .system))
        #expect(!model.needsConfirmation(changing: .python, to: .ownCopy))
        #expect(!model.needsConfirmation(changing: .node, to: .system))
        await model.chooseLocation(.python, executable: URL(fileURLWithPath: "/bin/sh"))
        #expect(choices.choice(for: .python) == .chosenLocation(path: "/bin/sh"))
        #expect(resets.count == 1)
        #expect(model.needsConfirmation(changing: .python, to: .ownCopy))
    }

    @Test func aChosenLocationMustRunAndBeNewEnough() async {
        let (model, choices, _) = makeModel(runnerLine: "v10.0.0")
        await model.chooseLocation(.node, executable: URL(fileURLWithPath: "/bin/sh"))
        #expect(choices.choice(for: .node) == nil)
        #expect(model.messages[.node]?.isEmpty == false)
        let (good, goodChoices, _) = makeModel(runnerLine: "v24.1.0")
        await good.chooseLocation(.node, executable: URL(fileURLWithPath: "/bin/sh"))
        #expect(goodChoices.choice(for: .node) == .chosenLocation(path: "/bin/sh"))
    }

    @Test func removingTheOwnCopyForgetsTheChoiceSoThePickerReturns() async {
        let (model, choices, root) = makeModel()
        defer { try? FileManager.default.removeItem(at: root) }
        await model.installOwnCopy(.python)
        model.removeOwnCopy(.python)
        #expect(choices.choice(for: .python) == nil)
        #expect(model.row(for: .python)?.status == .notChosen)
    }

    @Test func removeDoesNothingWhenTheOwnCopyIsNotTheChoice() {
        let (model, choices, _) = makeModel(existing: ["/fake/node"])
        model.removeOwnCopy(.node)
        #expect(choices.choice(for: .node) == .system)
    }
}
