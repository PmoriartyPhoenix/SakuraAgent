import Foundation

/// Remembers which strengths the user assigned to models typed in by hand
/// (the missing-model prompt's "Other" field), since such models aren't in
/// the bundled catalog and would otherwise count as covering nothing.
nonisolated struct UserModelCategoryStore: @unchecked Sendable {
    private static let key = "SakuraAgent.UserModelStrengths"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var assignments: [String: [ModelStrength]] {
        let stored = defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
        return stored.mapValues { $0.compactMap(ModelStrength.init(rawValue:)) }
    }

    func assign(modelName: String, strength: ModelStrength) {
        var stored = defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
        var strengths = stored[modelName] ?? []
        if !strengths.contains(strength.rawValue) { strengths.append(strength.rawValue) }
        stored[modelName] = strengths
        defaults.set(stored, forKey: Self.key)
    }
}

nonisolated extension ModelCapabilityCatalog {
    /// This catalog plus the user's hand-assigned strengths (added to an
    /// existing entry, or as a new non-router entry).
    func merged(with assignments: [String: [ModelStrength]]) -> ModelCapabilityCatalog {
        guard !assignments.isEmpty else { return self }
        var entriesByName = Dictionary(uniqueKeysWithValues: entries.map { ($0.modelName, $0) })
        for (name, strengths) in assignments {
            if let existing = entriesByName[name] {
                let combined = existing.strengths + strengths.filter { !existing.strengths.contains($0) }
                entriesByName[name] = ModelCapabilityEntry(modelName: name, strengths: combined, isRouterCandidate: existing.isRouterCandidate)
            } else {
                entriesByName[name] = ModelCapabilityEntry(modelName: name, strengths: strengths, isRouterCandidate: false)
            }
        }
        let originalOrder = entries.map(\.modelName)
        let newNames = entriesByName.keys.filter { !originalOrder.contains($0) }.sorted()
        return ModelCapabilityCatalog(entries: (originalOrder + newNames).compactMap { entriesByName[$0] })
    }
}
