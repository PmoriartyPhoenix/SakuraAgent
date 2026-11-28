import Foundation

/// Persists user-added custom triggers — the first settings store in this
/// app to hold a `Codable` array rather than a handful of flat fields,
/// since Chat Triggers is also the first Settings feature with an
/// editable list. `UserDefaults`-backed, same construction pattern as
/// every other store here (`EnsembleSettingsStore`, `WebSearchSettingsStore`).
/// Built-in triggers (`ChatTrigger.builtIns`) are never stored here — they're
/// fixed in code and always present.
nonisolated struct ChatTriggerSettingsStore: Sendable {
    private static let key = "SakuraAgent.ChatTriggers.Custom"

    // `UserDefaults` is documented thread-safe but not annotated `Sendable` in this SDK.
    private nonisolated(unsafe) let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var customTriggers: [ChatTrigger] {
        guard let data = defaults.data(forKey: Self.key), let decoded = try? JSONDecoder().decode([ChatTrigger].self, from: data) else {
            return []
        }
        return decoded
    }

    /// Every trigger Chat Triggers should match against — built-ins first,
    /// so a custom trigger can never shadow (or be shadowed by) one of the
    /// fixed phrases below it in iteration order.
    var allTriggers: [ChatTrigger] {
        ChatTrigger.builtIns + customTriggers
    }

    func addCustomTrigger(_ trigger: ChatTrigger) {
        var current = customTriggers
        current.append(trigger)
        save(current)
    }

    func removeCustomTrigger(id: UUID) {
        save(customTriggers.filter { $0.id != id })
    }

    private func save(_ triggers: [ChatTrigger]) {
        guard let data = try? JSONEncoder().encode(triggers) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
