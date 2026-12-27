import Testing
import Foundation
@testable import SakuraAgent

struct RuntimeLocatorTests {
    private func makeStore() -> RuntimeSourceChoiceStore {
        let suite = "RuntimeLocatorTests-\(UUID().uuidString)"
        return RuntimeSourceChoiceStore(defaults: UserDefaults(suiteName: suite)!)
    }

    private func makeLocator(store: RuntimeSourceChoiceStore, existing: Set<String>) -> RuntimeLocator {
        RuntimeLocator(choiceStore: store, ownCopyPaths: RuntimeOwnCopyPaths(root: URL(fileURLWithPath: "/own")), isExecutable: { existing.contains($0) })
    }

    @Test func versionsAreReadFromTheirOwnOutput() {
        #expect(RuntimeVersion.parse("v22.4.1\n") == RuntimeVersion(major: 22, minor: 4, patch: 1))
        #expect(RuntimeVersion.parse("Python 3.12.4") == RuntimeVersion(major: 3, minor: 12, patch: 4))
        #expect(RuntimeVersion.parse("Python 3.13") == RuntimeVersion(major: 3, minor: 13, patch: 0))
        #expect(RuntimeVersion.parse("no version here") == nil)
        #expect(RuntimeVersion(major: 3, minor: 9, patch: 0) < RuntimeVersion(major: 3, minor: 10, patch: 0))
    }

    @Test func aChoiceIsSavedPerRuntimeAndKept() {
        let store = makeStore()
        #expect(store.choice(for: .node) == nil)
        store.setChoice(.ownCopy, for: .node)
        store.setChoice(.chosenLocation(path: "/x/python3"), for: .python)
        #expect(store.choice(for: .node) == .ownCopy)
        #expect(store.choice(for: .python) == .chosenLocation(path: "/x/python3"))
        store.clearChoice(for: .node)
        #expect(store.choice(for: .node) == nil)
    }

    @Test func withNoChoiceTheUsualPlacesAreSearchedInTheCallersOrder() {
        let locator = makeLocator(store: makeStore(), existing: ["/usr/bin/python3", "/opt/homebrew/bin/python3"])
        #expect(locator.locate(.python, systemCandidates: ["/usr/bin/python3", "/opt/homebrew/bin/python3"])?.path == "/usr/bin/python3")
        #expect(locator.locate(.python, systemCandidates: ["/opt/homebrew/bin/python3", "/usr/bin/python3"])?.path == "/opt/homebrew/bin/python3")
        #expect(locator.lookup(.node, systemCandidates: ["/opt/homebrew/bin/node"]) == .notFound)
    }

    @Test func theOwnCopyIsUsedWhenChosenAndNeverReplacedByAnotherCopy() {
        let store = makeStore()
        store.setChoice(.ownCopy, for: .node)
        let present = makeLocator(store: store, existing: ["/own/node/bin/node", "/opt/homebrew/bin/node"])
        #expect(present.lookup(.node, systemCandidates: ["/opt/homebrew/bin/node"]) == .found(URL(fileURLWithPath: "/own/node/bin/node"), source: .ownCopy))
        // The own copy is gone but Homebrew has one: still reported missing, no silent fallback.
        let gone = makeLocator(store: store, existing: ["/opt/homebrew/bin/node"])
        #expect(gone.lookup(.node, systemCandidates: ["/opt/homebrew/bin/node"]) == .missingChosen(.ownCopy))
        #expect(gone.locate(.node, systemCandidates: ["/opt/homebrew/bin/node"]) == nil)
    }

    @Test func aChosenLocationIsUsedAsIsAndNeverReplaced() {
        let store = makeStore()
        store.setChoice(.chosenLocation(path: "/mine/bin/python3"), for: .python)
        let present = makeLocator(store: store, existing: ["/mine/bin/python3", "/usr/bin/python3"])
        #expect(present.locate(.python, systemCandidates: ["/usr/bin/python3"])?.path == "/mine/bin/python3")
        let gone = makeLocator(store: store, existing: ["/usr/bin/python3"])
        #expect(gone.lookup(.python, systemCandidates: ["/usr/bin/python3"]) == .missingChosen(.chosenLocation(path: "/mine/bin/python3")))
    }

    @Test func aChosenSystemCopyThatDisappearedIsReportedMissing() {
        let store = makeStore()
        store.setChoice(.system, for: .node)
        let locator = makeLocator(store: store, existing: [])
        #expect(locator.lookup(.node, systemCandidates: ["/opt/homebrew/bin/node"]) == .missingChosen(.system))
    }

    @Test func aWorkingInstallIsRecordedAsSystemWithoutAskingAndOnlyOnce() {
        let store = makeStore()
        let locator = makeLocator(store: store, existing: ["/opt/homebrew/bin/node"])
        #expect(locator.recordExistingInstallIfNeeded(.node, systemCandidates: ["/opt/homebrew/bin/node"]))
        #expect(store.choice(for: .node) == .system)
        #expect(!locator.recordExistingInstallIfNeeded(.node, systemCandidates: ["/opt/homebrew/bin/node"]))
        // Nothing installed: nothing is recorded, so the picker can still be shown.
        #expect(!locator.recordExistingInstallIfNeeded(.python, systemCandidates: ["/usr/bin/python3"]))
        #expect(store.choice(for: .python) == nil)
    }

    @Test func ownCopiesLiveUnderTheAppsOwnFolder() {
        let paths = RuntimeOwnCopyPaths(root: URL(fileURLWithPath: "/support/Runtimes"))
        #expect(paths.executableURL(for: .node).path == "/support/Runtimes/node/bin/node")
        #expect(paths.executableURL(for: .python).path == "/support/Runtimes/python/bin/python3")
    }
}

struct RuntimeLocationValidatorTests {
    private struct FakeRunner: ProcessRunner {
        let lines: [String]
        func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
            AsyncStream { continuation in
                for line in lines { continuation.yield(ProcessOutputLine(stream: .standardOutput, text: line)) }
                continuation.finish()
            }
        }
    }

    private let shell = URL(fileURLWithPath: "/bin/sh")  // exists and is executable

    @Test func aNewEnoughProgramIsValid() async {
        let validator = RuntimeLocationValidator(processRunner: FakeRunner(lines: ["Python 3.12.4"]))
        #expect(await validator.validate(shell, as: .python) == .valid(RuntimeVersion(major: 3, minor: 12, patch: 4)))
    }

    @Test func anOldProgramIsRejectedWithBothVersions() async {
        let validator = RuntimeLocationValidator(processRunner: FakeRunner(lines: ["v12.0.0"]))
        #expect(await validator.validate(shell, as: .node) == .tooOld(found: RuntimeVersion(major: 12, minor: 0, patch: 0), needed: RuntimeKind.node.minimumVersion))
    }

    @Test func aProgramThatPrintsNoVersionIsRejected() async {
        let validator = RuntimeLocationValidator(processRunner: FakeRunner(lines: ["hello"]))
        #expect(await validator.validate(shell, as: .node) == .versionUnreadable)
    }

    @Test func aMissingFileIsRejectedWithoutRunningAnything() async {
        let validator = RuntimeLocationValidator(processRunner: FakeRunner(lines: ["v22.0.0"]))
        #expect(await validator.validate(URL(fileURLWithPath: "/nowhere/node"), as: .node) == .notExecutable)
    }
}
