import Foundation

/// Narrow seam for "given everything currently stored, return a cleaned-up
/// replacement set," so `UserPreferenceMemoryMaintainer` is testable
/// without a real Ollama server.
nonisolated protocol UserPreferenceConsolidationInferenceClient: Sendable {
    func consolidate(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

private struct UserPreferenceConsolidationReply: Decodable {
    struct Item: Decodable { let key: String; let category: String; let value: String }
    let preferences: [Item]
}

/// Runs once per launch (throttled to once a day) as a non-blocking splash
/// step — the same "never required to pass startup" shape as
/// `StartupCoordinator.fetchKanjiGradeDataIfNeeded()`. Reviews everything
/// `UserPreferenceMemoryStore` has learned and asks a model to merge
/// near-duplicates, resolve contradictions (keeping whichever reads as
/// more recent or specific), and drop anything no longer useful — the
/// backstop that keeps per-turn learning
/// (`UserPreferenceLearningPostGenerationTask`) from slowly drifting into
/// a messy, self-contradicting list even on the turns its own key-reuse
/// nudge doesn't catch.
nonisolated struct UserPreferenceMemoryMaintainer {
    /// Below this count, consolidation has nothing meaningful to do —
    /// skip the model call entirely rather than spending a round trip on
    /// a handful of rows.
    static let minimumEntryCountToConsolidate = 8
    private static let lastRunDateKey = "SakuraAgent.UserPreferenceMemory.LastMaintenanceRunDate"
    private static let minimumInterval: TimeInterval = 24 * 60 * 60

    private let store: UserPreferenceMemoryStore
    private let client: any UserPreferenceConsolidationInferenceClient
    private let modelName: String
    private let numCtx: Int
    private let defaults: UserDefaults

    init(
        store: UserPreferenceMemoryStore,
        client: any UserPreferenceConsolidationInferenceClient = OllamaUserPreferenceConsolidationInferenceClient(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 4096,
        defaults: UserDefaults = .standard
    ) {
        self.store = store
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
        self.defaults = defaults
    }

    /// Never throws, mirroring every other best-effort startup check in
    /// this app — a skipped, failed, or rejected consolidation just
    /// leaves the store exactly as it was.
    func maintainIfNeeded(now: Date = Date()) async {
        guard isDue(now: now) else { return }
        let all = await store.allEntries()
        guard all.count >= Self.minimumEntryCountToConsolidate else {
            defaults.set(now, forKey: Self.lastRunDateKey)
            return
        }

        let listing = all
            .sorted { $0.key < $1.key }
            .map { "- key: \($0.key) | category: \($0.category) | value: \($0.value)" }
            .joined(separator: "\n")
        let userPrompt = "Current entries:\n\(listing)"

        defer { defaults.set(now, forKey: Self.lastRunDateKey) }
        guard
            let raw = try? await client.consolidate(systemPrompt: Self.systemPrompt, userPrompt: userPrompt, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(UserPreferenceConsolidationReply.self, from: data)
        else {
            return
        }
        let cleaned = reply.preferences
            .filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { UserPreferenceFact(key: $0.key, category: $0.category, value: $0.value) }

        // Never apply a result that would wipe out everything that was
        // there — a malformed or overly aggressive reply leaves the store
        // untouched rather than erasing real learnings.
        guard !cleaned.isEmpty else { return }
        await store.replaceAll(with: cleaned)
    }

    private func isDue(now: Date) -> Bool {
        guard let lastRun = defaults.object(forKey: Self.lastRunDateKey) as? Date else { return true }
        return now.timeIntervalSince(lastRun) > Self.minimumInterval
    }

    private static let systemPrompt = """
    You maintain a small memory of durable facts an AI tutoring app has learned about one \
    user across past conversations. You are given every entry currently stored, each with \
    a key, category, and one-sentence value. Clean it up:

    - Merge entries that describe the same underlying fact under different keys, keeping \
    one of the existing keys.
    - When two entries contradict each other, keep only the one that reads as more recent \
    or more specific, and drop the other.
    - Drop entries that are no longer useful (overly specific one-off details that slipped \
    in, or facts superseded by another entry).
    - Keep wording short — one sentence per value.
    - Keep at most 40 entries, the most useful ones, if there are more than that.

    Reply with JSON only, the complete replacement set: {"preferences": [{"key": "...", \
    "category": "<communication_style|background|goal|subject_focus|other>", "value": \
    "..."}]}. If everything currently stored is already clean and distinct, return it \
    unchanged rather than inventing changes.
    """
}
