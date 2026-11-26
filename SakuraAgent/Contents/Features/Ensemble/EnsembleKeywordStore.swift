import Foundation

/// What a keyword tells the planner about a question, and so which agents
/// run for it. The settings screen explains each one (see
/// `EnsembleKeywordsSettingsView`).
nonisolated enum EnsembleKeywordClassification: String, Codable, CaseIterable, Identifiable, Sendable {
    /// The whole message is this phrase: only the main model answers.
    case smallTalk
    /// The whole message asks how the assistant is doing: it answers with its real status.
    case status
    /// The question needs current or looked-up facts: web search joins the panel.
    case freshFacts
    /// The question is math: the Python solver and step-by-step agent run.
    case math
    /// The question needs depth: the full panel of models runs.
    case complex

    var id: String { rawValue }
}

/// One keyword (or phrase) the user taught the planner, and how to treat it.
nonisolated struct EnsembleKeywordRule: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var keyword: String
    var classification: EnsembleKeywordClassification
}

/// Persists the keywords the user added to the question planner across
/// launches, `UserDefaults`-backed like `EnsembleSettingsStore`. `@unchecked
/// Sendable` for the same reason: `EnsemblePanel` (a `Sendable` struct) reads
/// it, and `UserDefaults` is safe to use from any thread in practice.
nonisolated struct EnsembleKeywordStore: @unchecked Sendable {
    private static let rulesKey = "SakuraAgent.Ensemble.KeywordRules"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var rules: [EnsembleKeywordRule] {
        guard let data = defaults.data(forKey: Self.rulesKey),
              let decoded = try? JSONDecoder().decode([EnsembleKeywordRule].self, from: data)
        else { return [] }
        return decoded
    }

    /// Adds `keyword` under `classification`. The same keyword is only kept once, so adding
    /// it again re-files it under the new classification. Returns false for a blank keyword.
    @discardableResult
    func add(keyword: String, classification: EnsembleKeywordClassification) -> Bool {
        let normalized = Self.normalized(keyword)
        guard !normalized.isEmpty else { return false }
        var current = rules
        if let index = current.firstIndex(where: { $0.keyword == normalized }) {
            current[index].classification = classification
        } else {
            current.append(EnsembleKeywordRule(keyword: normalized, classification: classification))
        }
        save(current)
        return true
    }

    func setClassification(_ classification: EnsembleKeywordClassification, for id: EnsembleKeywordRule.ID) {
        var current = rules
        guard let index = current.firstIndex(where: { $0.id == id }) else { return }
        current[index].classification = classification
        save(current)
    }

    func remove(id: EnsembleKeywordRule.ID) {
        save(rules.filter { $0.id != id })
    }

    /// Lowercased and trimmed, since the planner matches against the lowercased question.
    static func normalized(_ keyword: String) -> String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func save(_ rules: [EnsembleKeywordRule]) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: Self.rulesKey)
    }
}
