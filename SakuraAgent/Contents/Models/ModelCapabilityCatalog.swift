import Foundation

/// One strength an installed model can have, used to describe it to the
/// router model and to pick mode defaults. Matches the plan's capability
/// list exactly: general, reasoning, code, Japanese, small/fast.
nonisolated enum ModelStrength: String, Codable, Sendable, CaseIterable {
    case general
    case reasoning
    case code
    case japanese
    case smallFast
    /// Can read images — what lets an attached picture be described and searched.
    case vision
}

/// One installed model's strengths and whether it's a candidate router model.
nonisolated struct ModelCapabilityEntry: Codable, Sendable, Equatable, Identifiable {
    var id: String { modelName }
    let modelName: String
    let strengths: [ModelStrength]
    let isRouterCandidate: Bool
}

/// Maps each installed model to its strengths, so the router prompt can
/// describe its options and so mode defaults can be looked up by strength.
/// **Capabilities are configured, not hardcoded from assumptions** (plan):
/// this loads from a bundled JSON file, the same pattern as
/// `RequiredModelManifest`, so the mapping can change without a rebuild.
nonisolated struct ModelCapabilityCatalog: Codable, Sendable, Equatable {
    let entries: [ModelCapabilityEntry]

    func strengths(for modelName: String) -> [ModelStrength] {
        entries.first { $0.modelName == modelName }?.strengths ?? []
    }

    func modelNames(with strength: ModelStrength) -> [String] {
        entries.filter { $0.strengths.contains(strength) }.map(\.modelName)
    }

    var routerCandidateModelNames: [String] {
        entries.filter(\.isRouterCandidate).map(\.modelName)
    }

    /// A compact, catalog-only description of every entry, for the router
    /// system prompt (plan: "keep the router prompt compact — catalog
    /// descriptions plus a truncated copy of the question").
    var promptDescription: String {
        entries
            .map { "\($0.modelName): \($0.strengths.map(\.rawValue).joined(separator: ", "))" }
            .joined(separator: "\n")
    }
}

nonisolated enum ModelCapabilityCatalogError: Error, Equatable {
    case resourceNotFound
    case decodingFailed
}

/// Loads `ModelCapabilityCatalog` from a JSON resource in the app bundle.
nonisolated enum ModelCapabilityCatalogLoader {
    static func load(bundle: Bundle = .main, resourceName: String = "ModelCapabilityCatalog") throws -> ModelCapabilityCatalog {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw ModelCapabilityCatalogError.resourceNotFound
        }
        let data = try Data(contentsOf: url)
        do {
            let bundled = try JSONDecoder().decode(ModelCapabilityCatalog.self, from: data)
            return bundled.merged(with: UserModelCategoryStore().assignments)
        } catch {
            throw ModelCapabilityCatalogError.decodingFailed
        }
    }
}
