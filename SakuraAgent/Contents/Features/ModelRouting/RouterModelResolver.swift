import Foundation

/// Picks which installed model does the routing, instead of hardcoding one
/// name. A router only needs a mid-sized general model — big enough to
/// classify reliably, small enough to answer in about a second — so any
/// installed model inside a size band that the catalog marks general (or, as
/// a fallback, reasoning) qualifies. Qwen is preferred; anything else that
/// fits (for example deepseek-r1) is used when no qwen model qualifies.
nonisolated struct RouterModelResolver: Sendable {
    let minimumSizeBytes: Int64
    let maximumSizeBytes: Int64
    let preferredFamilyPrefix: String

    init(minimumSizeBytes: Int64 = 2_000_000_000, maximumSizeBytes: Int64 = 9_000_000_000, preferredFamilyPrefix: String = "qwen") {
        self.minimumSizeBytes = minimumSizeBytes
        self.maximumSizeBytes = maximumSizeBytes
        self.preferredFamilyPrefix = preferredFamilyPrefix
    }

    /// The best qualifying installed model, or `nil` when none fits the size
    /// band — callers then keep their configured default.
    func resolve(installedModels: [InstalledModel], catalog: ModelCapabilityCatalog) -> String? {
        installedModels
            .filter { (minimumSizeBytes...maximumSizeBytes).contains($0.sizeBytes) }
            .compactMap { model -> (model: InstalledModel, tier: Int)? in
                let strengths = catalog.strengths(for: model.name)
                if strengths.contains(.general) { return (model, 0) }
                if strengths.contains(.reasoning) { return (model, 1) }
                return nil
            }
            .sorted { lhs, rhs in
                let lhsFamily = lhs.model.name.hasPrefix(preferredFamilyPrefix) ? 0 : 1
                let rhsFamily = rhs.model.name.hasPrefix(preferredFamilyPrefix) ? 0 : 1
                if lhsFamily != rhsFamily { return lhsFamily < rhsFamily }
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.model.sizeBytes != rhs.model.sizeBytes { return lhs.model.sizeBytes > rhs.model.sizeBytes }
                return lhs.model.name < rhs.model.name
            }
            .first?.model.name
    }
}
