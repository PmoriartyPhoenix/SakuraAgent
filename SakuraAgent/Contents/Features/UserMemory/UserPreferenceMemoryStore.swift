import Foundation
import SwiftData

/// One key/category/value triple ready to be written into
/// `UserPreferenceMemoryStore` — the common currency between
/// `UserPreferenceExtractor` (one fact at a time, after each turn) and
/// `UserPreferenceMemoryMaintainer` (a whole replacement set, at startup).
nonisolated struct UserPreferenceFact: Equatable, Sendable {
    var key: String
    var category: String
    var value: String
}

/// Fixed category taxonomy for a preference entry — shared by the
/// extraction/consolidation prompts' JSON schema (`OllamaUserPreferenceExtractionInferenceClient`,
/// `OllamaUserPreferenceConsolidationInferenceClient`) and
/// `UserPreferenceMemoryWindowView`'s picker, so the model and the manual
/// editor can never drift onto different category strings.
nonisolated enum UserPreferenceCategory: String, CaseIterable, Identifiable, Sendable {
    case communicationStyle = "communication_style"
    case background = "background"
    case goal = "goal"
    case subjectFocus = "subject_focus"
    case other = "other"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .communicationStyle: String(localized: "Communication style")
        case .background: String(localized: "Background")
        case .goal: String(localized: "Goal")
        case .subjectFocus: String(localized: "Subject focus")
        case .other: String(localized: "Other")
        }
    }
}

/// Persists durable, learned user preferences in their own per-user
/// SwiftData store (`<Application Support>/SakuraAgent/UserMemory/store.sqlite`),
/// separate from ManifoldKit's own chat-session store. Bounded by
/// `maximumStoredPreferences` and keyed uniquely by a normalized `key`, so
/// re-learning something already known overwrites it in place rather than
/// growing the table or leaving two contradictory rows behind —
/// `UserPreferenceMemoryMaintainer`'s startup pass is the backstop for
/// drift this alone doesn't catch.
actor UserPreferenceMemoryStore {
    static let maximumStoredPreferences = 200

    private let context: ModelContext

    init(container: ModelContainer = UserPreferenceMemoryStore.makeDefaultContainer()) {
        self.context = ModelContext(container)
    }

    static func makeDefaultContainer() -> ModelContainer {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("SakuraAgent/UserMemory", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(url: directory.appendingPathComponent("store.sqlite"))
        if let container = try? ModelContainer(for: UserPreferenceMemory.self, configurations: configuration) {
            return container
        }
        return (try? ModelContainer(for: UserPreferenceMemory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
            ?? (try! ModelContainer(for: UserPreferenceMemory.self))
    }

    /// Existing keys, offered to the extraction prompt so it reuses one
    /// instead of minting a near-duplicate ("prefers_concise" vs
    /// "likes_short_answers") for the same fact.
    func allKeys() -> [String] {
        (try? context.fetch(FetchDescriptor<UserPreferenceMemory>()))?.map(\.key) ?? []
    }

    func allEntries() -> [UserPreferenceFact] {
        (try? context.fetch(FetchDescriptor<UserPreferenceMemory>()))?.map {
            UserPreferenceFact(key: $0.key, category: $0.category, value: $0.value)
        } ?? []
    }

    /// `nil` when nothing has been learned yet, so callers can skip adding
    /// an empty section to the system prompt.
    func formattedForSystemPrompt() -> String? {
        guard let all = try? context.fetch(FetchDescriptor<UserPreferenceMemory>()), !all.isEmpty else { return nil }
        let lines = all
            .sorted { $0.category == $1.category ? $0.key < $1.key : $0.category < $1.category }
            .map { "- \($0.category): \($0.value)" }
            .joined(separator: "\n")
        return """
        Known things about this user, learned from earlier conversations. Apply them \
        silently without restating them unless relevant to the current answer or the user \
        asks what you know:
        \(lines)
        """
    }

    /// Normalizes `key`/`category` so trivial variations in what a model
    /// emits collapse onto the same row, then overwrites in place if it
    /// already exists — adds a new row (evicting the oldest if that would
    /// exceed `maximumStoredPreferences`) otherwise.
    @discardableResult
    func upsert(key: String, category: String, value: String) -> Bool {
        let normalizedKey = Self.normalize(key, maxLength: 64)
        let normalizedCategory = Self.normalize(category, maxLength: 32)
        let trimmedValue = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !normalizedKey.isEmpty, !trimmedValue.isEmpty else { return false }

        var descriptor = FetchDescriptor<UserPreferenceMemory>(predicate: #Predicate { $0.key == normalizedKey })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            existing.category = normalizedCategory
            existing.value = trimmedValue
            existing.updatedAt = .now
        } else {
            context.insert(UserPreferenceMemory(key: normalizedKey, category: normalizedCategory, value: trimmedValue))
            evictOverflowIfNeeded()
        }
        try? context.save()
        return true
    }

    /// Removes one entry by key — the management window's delete action.
    /// No-op if `key` (after normalization) doesn't match anything.
    func remove(key: String) {
        let normalizedKey = Self.normalize(key, maxLength: 64)
        var descriptor = FetchDescriptor<UserPreferenceMemory>(predicate: #Predicate { $0.key == normalizedKey })
        descriptor.fetchLimit = 1
        guard let existing = try? context.fetch(descriptor).first else { return }
        context.delete(existing)
        try? context.save()
    }

    /// Full replace used by the startup consolidation pass
    /// (`UserPreferenceMemoryMaintainer`): deletes anything not present in
    /// `facts`, then upserts each — unlike `upsert(key:category:value:)`,
    /// which only ever touches one row at a time.
    func replaceAll(with facts: [UserPreferenceFact]) {
        let keptKeys = Set(facts.map { Self.normalize($0.key, maxLength: 64) })
        if let all = try? context.fetch(FetchDescriptor<UserPreferenceMemory>()) {
            for item in all where !keptKeys.contains(item.key) {
                context.delete(item)
            }
        }
        for fact in facts {
            upsert(key: fact.key, category: fact.category, value: fact.value)
        }
    }

    /// Keeps the table bounded regardless of how aggressively new facts
    /// get learned — evicts the least-recently-updated rows first.
    private func evictOverflowIfNeeded() {
        guard let all = try? context.fetch(FetchDescriptor<UserPreferenceMemory>()), all.count > Self.maximumStoredPreferences else { return }
        let overflow = all.count - Self.maximumStoredPreferences
        for item in all.sorted(by: { $0.updatedAt < $1.updatedAt }).prefix(overflow) {
            context.delete(item)
        }
    }

    private static func normalize(_ raw: String, maxLength: Int) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result = ""
        var lastWasUnderscore = false
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasUnderscore = false
            } else if !lastWasUnderscore {
                result.append("_")
                lastWasUnderscore = true
            }
        }
        return String(result.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }
}
