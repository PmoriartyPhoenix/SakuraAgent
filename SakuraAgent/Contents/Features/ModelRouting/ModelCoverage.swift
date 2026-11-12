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
    static func missingCategories(installedModelNames: [String], catalog: ModelCapabilityCatalog) -> [ModelCategory] {
        ModelCategory.allCases.filter { category in
            !installedModelNames.contains { catalog.strengths(for: $0).contains(category.strength) }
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
