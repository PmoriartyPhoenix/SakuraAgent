import Foundation

/// One entry in the model manifest: an Ollama model name and whether startup
/// blocks on it being present.
nonisolated struct ManifestModelEntry: Codable, Sendable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let required: Bool
}

/// The set of Ollama models SakuraAgent needs, loaded from a bundled
/// configuration file rather than hardcoded, so the list can change without a
/// rebuild (plan §3: "Required models ... The list lives in a configuration
/// file, not in code").
nonisolated struct RequiredModelManifest: Codable, Sendable, Equatable {
    let models: [ManifestModelEntry]

    var requiredModelNames: [String] { models.filter(\.required).map(\.name) }
    var optionalModelNames: [String] { models.filter { !$0.required }.map(\.name) }

    /// Which required models are missing from `installedModelNames`.
    func missingRequiredModels(installedModelNames: [String]) -> [String] {
        let installed = Set(installedModelNames)
        return requiredModelNames.filter { !installed.contains($0) }
    }
}

nonisolated enum RequiredModelManifestError: Error, Equatable {
    case resourceNotFound
    case decodingFailed
}

/// Loads `RequiredModelManifest` from a JSON resource in the app bundle.
nonisolated enum RequiredModelManifestLoader {
    static func load(bundle: Bundle = .main, resourceName: String = "RequiredModelManifest") throws -> RequiredModelManifest {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw RequiredModelManifestError.resourceNotFound
        }
        let data = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(RequiredModelManifest.self, from: data)
        } catch {
            throw RequiredModelManifestError.decodingFailed
        }
    }
}
