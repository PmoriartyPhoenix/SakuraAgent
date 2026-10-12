import Testing
import Foundation
@testable import SakuraAgent

struct RequiredModelManifestTests {
    @Test func missingRequiredModelsExcludesInstalledOnes() {
        let manifest = RequiredModelManifest(models: [
            ManifestModelEntry(name: "qwen3:8b", required: true),
            ManifestModelEntry(name: "deepseek-r1:8b", required: true),
            ManifestModelEntry(name: "qwen3:4b", required: false),
        ])

        let missing = manifest.missingRequiredModels(installedModelNames: ["qwen3:8b"])

        #expect(missing == ["deepseek-r1:8b"])
    }

    @Test func missingRequiredModelsIsEmptyWhenAllPresent() {
        let manifest = RequiredModelManifest(models: [
            ManifestModelEntry(name: "qwen3:8b", required: true),
        ])

        #expect(manifest.missingRequiredModels(installedModelNames: ["qwen3:8b", "extra:1b"]).isEmpty)
    }

    @Test func requiredAndOptionalNamesSplitCorrectly() {
        let manifest = RequiredModelManifest(models: [
            ManifestModelEntry(name: "required-model", required: true),
            ManifestModelEntry(name: "optional-model", required: false),
        ])

        #expect(manifest.requiredModelNames == ["required-model"])
        #expect(manifest.optionalModelNames == ["optional-model"])
    }

    @Test func decodesFromJSON() throws {
        let json = """
        {
          "models": [
            { "name": "qwen3:8b", "required": true },
            { "name": "qwen3:4b", "required": false }
          ]
        }
        """
        let manifest = try JSONDecoder().decode(RequiredModelManifest.self, from: Data(json.utf8))

        #expect(manifest.requiredModelNames == ["qwen3:8b"])
        #expect(manifest.optionalModelNames == ["qwen3:4b"])
    }

    @Test func loaderThrowsWhenResourceMissing() {
        #expect(throws: RequiredModelManifestError.resourceNotFound) {
            try RequiredModelManifestLoader.load(bundle: Bundle(for: BundleMarker.self), resourceName: "DoesNotExist")
        }
    }

    @Test func loaderThrowsWhenResourceDoesNotDecodeAsAManifest() {
        // Reuses a real bundled resource with a different JSON shape
        // (`ModelCapabilityCatalog.json` has an "entries" array, not
        // "models") rather than adding a dedicated malformed-JSON fixture.
        #expect(throws: RequiredModelManifestError.decodingFailed) {
            try RequiredModelManifestLoader.load(bundle: .main, resourceName: "ModelCapabilityCatalog")
        }
    }

    @Test func entryIdentityIsItsName() {
        #expect(ManifestModelEntry(name: "qwen3:8b", required: true).id == "qwen3:8b")
    }
}

private final class BundleMarker {}
