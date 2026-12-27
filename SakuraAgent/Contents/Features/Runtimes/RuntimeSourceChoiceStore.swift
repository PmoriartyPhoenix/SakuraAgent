import Foundation

/// Remembers, per runtime, where it comes from. A choice is saved once and stays until the person changes it.
nonisolated struct RuntimeSourceChoiceStore: @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ kind: RuntimeKind) -> String { "runtimeSource.\(kind.rawValue)" }

    /// The saved source, or `nil` if nothing has been chosen yet.
    func choice(for kind: RuntimeKind) -> RuntimeSource? {
        guard let data = defaults.data(forKey: key(kind)) else { return nil }
        return try? JSONDecoder().decode(RuntimeSource.self, from: data)
    }

    func setChoice(_ source: RuntimeSource, for kind: RuntimeKind) {
        guard let data = try? JSONEncoder().encode(source) else { return }
        defaults.set(data, forKey: key(kind))
    }

    func clearChoice(for kind: RuntimeKind) {
        defaults.removeObject(forKey: key(kind))
    }
}
