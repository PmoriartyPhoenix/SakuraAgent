import Foundation

/// A user-added mode. Unlike the 3 built-in `AssistantMode` cases, every
/// field here is stored flat and already fully resolved — `instructions`
/// and `toneInstructionLine` are computed once, by `composeMode`, at the
/// moment this mode is created or edited (never re-derived from `parent`
/// at chat time). See `Docs/Decisions/Phase17-Custom-Assistant-Modes.md`.
nonisolated struct CustomModeDefinition: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String
    var description: String
    /// This mode's complete system prompt — for a root mode (no parent),
    /// just its own authored text; for a mode with a parent, the
    /// parent's own already-resolved `instructions` plus this mode's own
    /// addition, joined with a blank line.
    var instructions: String
    /// The merged tone *description* only — never the fixed
    /// subordination/gate sentence every mode's tone carries, which is
    /// applied once at injection time by whoever reads this (see
    /// `ChatRuntimeCoordinator.applyModeAndLanguage()`). Empty means no
    /// tone preference at all, same as a built-in mode set to "Default."
    var toneInstructionLine: String
    /// This mode's own addition only — what the person actually typed,
    /// before it was merged with the parent's resolved `instructions`.
    /// Never read when resolving a chat prompt (`instructions` already
    /// has it folded in); kept only so editing this mode later can
    /// re-populate the form with exactly what was last authored, since
    /// the merge into `instructions` is one-way and can't be reversed
    /// back out of the combined text.
    var ownInstructionsAddition: String
    /// This mode's own tone choice only, for the same edit-recall reason
    /// as `ownInstructionsAddition` — `toneInstructionLine` already has
    /// it merged in and is never read backwards.
    var ownTone: ResponseToneStyle
    /// What this mode was created from, kept for display and for
    /// enforcing the one-parent-one-child chain — never read again to
    /// resolve a prompt at chat time.
    var parent: ModeReference?
    /// Copied down from `parent` at creation time (`true` if the parent
    /// is `.builtIn(.homeworkHelper)` or the parent's own
    /// `isHomeworkDerived` is `true`). Restricts which tone choices this
    /// mode — and anything that later inherits from it — can offer, so
    /// "Direct & Concise" can never re-enter a chain that passes through
    /// Homework Helper.
    var isHomeworkDerived: Bool
}

/// Persists user-added custom modes — `UserDefaults`-backed `Codable`
/// array, same construction pattern as `ChatTriggerSettingsStore`. Built-in
/// modes are never stored here; they're fixed in `AssistantMode`.
nonisolated struct CustomModeStore {
    private static let key = "SakuraAgent.CustomModes"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var customModes: [CustomModeDefinition] {
        guard let data = defaults.data(forKey: Self.key), let decoded = try? JSONDecoder().decode([CustomModeDefinition].self, from: data) else {
            return []
        }
        return decoded
    }

    func mode(id: UUID) -> CustomModeDefinition? {
        customModes.first { $0.id == id }
    }

    /// Whether `parent` already has a child other than `excludingID` —
    /// the one-parent-one-child rule (never a tree: a mode can be the
    /// parent of at most one custom mode at a time).
    func hasExistingChild(for parent: ModeReference, excluding excludingID: UUID?) -> Bool {
        customModes.contains { $0.parent == parent && $0.id != excludingID }
    }

    /// Whether `candidateParent` is `mode` itself or one of its own
    /// descendants — picking it as a parent would create a cycle.
    func wouldCreateCycle(assigning candidateParent: ModeReference, toModeWithID modeID: UUID) -> Bool {
        var current: ModeReference? = candidateParent
        var guardCount = 0
        while case .custom(let currentID)? = current {
            if currentID == modeID { return true }
            guard let found = mode(id: currentID) else { return false }
            current = found.parent
            guardCount += 1
            if guardCount > customModes.count { return true } // already-corrupt data; fail safe
        }
        return false
    }

    /// `false` (no save) if `mode.parent` already has a different child,
    /// or if `mode.parent` would create a cycle — the caller should treat
    /// either as "pick a different parent," not silently drop the save.
    @discardableResult
    func addOrUpdate(_ mode: CustomModeDefinition) -> Bool {
        if let parent = mode.parent {
            guard !hasExistingChild(for: parent, excluding: mode.id) else { return false }
            guard !wouldCreateCycle(assigning: parent, toModeWithID: mode.id) else { return false }
        }
        var current = customModes
        if let index = current.firstIndex(where: { $0.id == mode.id }) {
            current[index] = mode
        } else {
            current.append(mode)
        }
        save(current)
        return true
    }

    /// `false` (no delete) if another custom mode still has this one as
    /// its parent — delete the child first, so a chain is never silently
    /// orphaned.
    @discardableResult
    func remove(id: UUID) -> Bool {
        guard !hasExistingChild(for: .custom(id), excluding: nil) else { return false }
        save(customModes.filter { $0.id != id })
        return true
    }

    private func save(_ modes: [CustomModeDefinition]) {
        guard let data = try? JSONEncoder().encode(modes) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
