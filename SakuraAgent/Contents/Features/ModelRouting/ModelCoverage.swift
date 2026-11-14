import Foundation

/// The four kinds of model the app wants installed at all times: one to
/// write code, one to read images, one for everyday questions, and one that
/// reasons step by step ("thinking").
nonisolated enum ModelCategory: CaseIterable, Equatable, Sendable {
    case code
    case vision
    case general
    case thinking

    /// The catalog strength that fills this category.
    var strength: ModelStrength {
        switch self {
        case .code: return .code
        case .vision: return .vision
        case .general: return .general
        case .thinking: return .reasoning
        }
    }

    var displayName: String {
        switch self {
        case .code: return String(localized: "code")
        case .vision: return String(localized: "vision")
        case .general: return String(localized: "general")
        case .thinking: return String(localized: "thinking")
        }
    }
}

/// Checks which `ModelCategory`s have no installed model and which manifest
/// models could fill them. Classification comes from
/// `ModelCapabilityCatalog`'s configured strengths, not from model names.
nonisolated enum ModelCoverage {
    /// `connectorServices` are enabled, ready cloud connectors; one that
    /// covers a category's strength fills it even with no local model.
    static func missingCategories(installedModelNames: [String], catalog: ModelCapabilityCatalog, connectorServices: [ConnectorService] = []) -> [ModelCategory] {
        ModelCategory.allCases.filter { category in
            !installedModelNames.contains { catalog.strengths(for: $0).contains(category.strength) }
                && !connectorServices.contains { $0.coveredStrengths.contains(category.strength) }
        }
    }

    /// Categories with no local model that an enabled connector fills, with
    /// the first connector that does — so the UI can say "covered by X (cloud)".
    static func categoriesCoveredByConnectors(installedModelNames: [String], catalog: ModelCapabilityCatalog, connectorServices: [ConnectorService]) -> [(category: ModelCategory, service: ConnectorService)] {
        ModelCategory.allCases.compactMap { category in
            guard !installedModelNames.contains(where: { catalog.strengths(for: $0).contains(category.strength) }),
                  let service = connectorServices.first(where: { $0.coveredStrengths.contains(category.strength) })
            else { return nil }
            return (category, service)
        }
    }

    /// For each missing category, the first manifest model with that
    /// strength that isn't installed yet (deduplicated, in category order).
    static func recommendedModelNames(
        for missing: [ModelCategory],
        installedModelNames: [String],
        manifest: RequiredModelManifest,
        catalog: ModelCapabilityCatalog
    ) -> [String] {
        var recommended: [String] = []
        for category in missing {
            let candidate = manifest.models.map(\.name).first {
                !installedModelNames.contains($0) && catalog.strengths(for: $0).contains(category.strength)
            }
            if let candidate, !recommended.contains(candidate) { recommended.append(candidate) }
        }
        return recommended
    }
}
