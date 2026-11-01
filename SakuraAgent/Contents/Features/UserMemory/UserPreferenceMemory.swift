import Foundation
import SwiftData

/// One durable fact learned about the user — a preference, background
/// detail, or ongoing goal that should carry across unrelated
/// conversations. `key` is unique and normalized (lowercase, snake_case)
/// so re-learning the same fact overwrites this row instead of creating a
/// near-duplicate that could contradict it; see
/// `UserPreferenceMemoryStore.upsert`.
@Model
final class UserPreferenceMemory {
    @Attribute(.unique) var key: String
    var category: String
    var value: String
    var updatedAt: Date

    init(key: String, category: String, value: String, updatedAt: Date = .now) {
        self.key = key
        self.category = category
        self.value = value
        self.updatedAt = updatedAt
    }
}
