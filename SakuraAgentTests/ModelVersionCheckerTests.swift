import Testing
import Foundation
@testable import SakuraAgent

private struct FakeLocalDigests: LocalModelDigestListing {
    let digests: [String: String]
    func localDigests() async -> [String: String] { digests }
}

private struct FakeRegistry: RegistryManifestDigestFetching {
    let digests: [String: String]
    func digest(forModel name: String) async -> String? { digests[name] }
}

struct ModelVersionCheckerTests {
    private func checker(local: [String: String], remote: [String: String]) -> ModelVersionChecker {
        ModelVersionChecker(localDigests: FakeLocalDigests(digests: local), registry: FakeRegistry(digests: remote))
    }

    @Test func aDifferingRegistryDigestMeansTheModelIsOutdated() async {
        let outdated = await checker(
            local: ["qwen3:8b": "aaa", "qwen3:4b": "bbb"],
            remote: ["qwen3:8b": "aaa", "qwen3:4b": "ccc"]
        ).outdatedModelNames(among: ["qwen3:8b", "qwen3:4b"])
        #expect(outdated == ["qwen3:4b"])
    }

    @Test func identicalDigestsMeanNothingIsOutdated() async {
        let outdated = await checker(local: ["m:1": "x"], remote: ["m:1": "x"]).outdatedModelNames(among: ["m:1"])
        #expect(outdated.isEmpty)
    }

    @Test func modelsThatAreNotInstalledAreNotOutdated() async {
        let outdated = await checker(local: [:], remote: ["m:1": "x"]).outdatedModelNames(among: ["m:1"])
        #expect(outdated.isEmpty)
    }

    @Test func aModelWhoseRegistryDigestCannotBeReadIsLeftAlone() async {
        let outdated = await checker(local: ["m:1": "x"], remote: [:]).outdatedModelNames(among: ["m:1"])
        #expect(outdated.isEmpty)
    }

    @Test func registryReferencesCoverLibraryNamespacedAndUntaggedNames() {
        #expect(ModelVersionChecker.registryReference(for: "qwen3:8b")?.repository == "library/qwen3")
        #expect(ModelVersionChecker.registryReference(for: "qwen3:8b")?.tag == "8b")
        #expect(ModelVersionChecker.registryReference(for: "llama3")?.tag == "latest")
        #expect(ModelVersionChecker.registryReference(for: "someone/model:q4")?.repository == "someone/model")
        #expect(ModelVersionChecker.registryReference(for: "hf.co/user/model:Q4") == nil)
        #expect(ModelVersionChecker.registryReference(for: "not a model") == nil)
    }

    @Test func localDigestsParseFromAPITags() {
        let json = #"{"models":[{"name":"qwen3:4b","digest":"359d","size":1},{"name":"x:1","digest":"abc","size":2}]}"#
        #expect(OllamaLocalDigestLister.parse(Data(json.utf8)) == ["qwen3:4b": "359d", "x:1": "abc"])
        #expect(OllamaLocalDigestLister.parse(Data("garbage".utf8)).isEmpty)
    }

    @Test func sha256IsLowercaseHex() {
        // SHA-256 of "abc".
        #expect(OllamaRegistryManifestDigestFetcher.sha256Hex(of: Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: - UpdateChecker integration

    @Test func updateCheckerOffersOnlyOutdatedModelsWhenVersionsAreChecked() async throws {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true), ManifestModelEntry(name: "qwen3:4b", required: false)])
        let commandRunner = AllowlistedCommandRunner(
            processRunner: ScriptedProcessRunner(script: { _ in [] }),
            manifest: manifest,
            locateExecutable: { URL(fileURLWithPath: "/opt/homebrew/bin/\($0)") }
        )
        let versionChecker = checker(local: ["qwen3:8b": "a", "qwen3:4b": "b"], remote: ["qwen3:8b": "a", "qwen3:4b": "NEW"])
        let result = try await UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true }, modelVersionChecker: versionChecker).checkForUpdates()

        #expect(result.modelNamesToRecheck == ["qwen3:4b"])
        #expect(result.outdatedModelNames == ["qwen3:4b"])
    }

    @Test func updateCheckerWithoutAVersionCheckerKeepsTheRecheckEverythingFallback() async throws {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])
        let commandRunner = AllowlistedCommandRunner(
            processRunner: ScriptedProcessRunner(script: { _ in [] }),
            manifest: manifest,
            locateExecutable: { URL(fileURLWithPath: "/opt/homebrew/bin/\($0)") }
        )
        let result = try await UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true }).checkForUpdates()
        #expect(result.modelNamesToRecheck == ["qwen3:8b"])
        #expect(result.outdatedModelNames == nil)
    }
}

@MainActor
struct ModelUpgradeStartupTests {
    @Test func startupOffersAndPullsOnlyTheModelsThatReallyChanged() async {
        let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true), ManifestModelEntry(name: "qwen3:4b", required: false)])
        let processRunner = StreamTaggedFakeProcessRunner()
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { URL(fileURLWithPath: "/opt/homebrew/bin/\($0)") }
        )
        let versionChecker = ModelVersionChecker(
            localDigests: FakeLocalDigests(digests: ["qwen3:8b": "a", "qwen3:4b": "b"]),
            registry: FakeRegistry(digests: ["qwen3:8b": "a", "qwen3:4b": "NEW"])
        )
        let searxng = SearxngServiceController(
            paths: SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("model-upgrade-\(UUID().uuidString)")),
            processRunner: FakeProcessRunner()
        )
        let coordinator = StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: ["qwen3:8b", "qwen3:4b"]))),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { true }),
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxng,
            updateChecker: UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true }, modelVersionChecker: versionChecker),
            stepPacingDelay: .zero
        )

        await coordinator.checkForOllamaUpdatesIfNeeded()
        #expect(coordinator.upgradeOfferSummary == ["qwen3:4b"])

        coordinator.userConfirmedUpgrade()
        for _ in 0..<400 where coordinator.isUpgradeOffered || coordinator.isUpgradeInProgress {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(processRunner.invocations.contains(["pull", "qwen3:4b"]))
        #expect(!processRunner.invocations.contains(["pull", "qwen3:8b"]))
        #expect(!coordinator.isUpgradeOffered)
    }
}
