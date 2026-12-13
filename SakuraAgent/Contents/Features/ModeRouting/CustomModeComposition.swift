import Foundation

/// Flattens a custom mode's definition exactly once, at the moment it's
/// created or edited in Settings — never re-derived from `parent` at
/// chat time. See `Docs/Decisions/Phase17-Custom-Assistant-Modes.md`.
///
/// Reading a built-in parent's instructions/tone here is the *only*
/// place a custom mode's composition touches `AssistantMode.systemPrompt`
/// or `ResponseToneSettingsStore` — once copied down, a later change to
/// the built-in's tone setting does not retroactively change any custom
/// mode already derived from it, by design (a copy, not a live link).
/// Pure and synchronous, so a SwiftUI view can call it directly to show
/// a live preview as the person changes the parent/tone picker, before
/// ever pressing Save.
nonisolated struct ResolvedParentComposition: Equatable, Sendable {
    var instructions: String
    var toneInstructionLine: String
    var isHomeworkDerived: Bool

    static let none = ResolvedParentComposition(instructions: "", toneInstructionLine: "", isHomeworkDerived: false)
}

/// Resolves what `parent` already contributes — a built-in's real system
/// prompt and current tone setting, or a custom parent's own already-
/// flattened fields (a single non-recursive read, since every custom
/// mode is flattened at the moment it's saved). `nil` resolves to
/// `.none`, the base case for a root mode with nothing to inherit.
/// Exposed on its own (not just inlined into `composeMode`) so a
/// Settings view can use the same resolution both to build a live tone
/// preview and as `existingContext` for `PromptSafetyChecker` — the
/// instructions a new mode's own addition has to coexist with.
nonisolated func resolveParentComposition(
    _ parent: ModeReference?,
    customModeStore: CustomModeStore,
    toneSettings: ResponseToneSettingsStore = ResponseToneSettingsStore()
) -> ResolvedParentComposition {
    switch parent {
    case .builtIn(let mode):
        return ResolvedParentComposition(
            instructions: mode.systemPrompt(language: .english),
            toneInstructionLine: toneSettings.tone(for: mode).promptInstruction,
            isHomeworkDerived: mode == .homeworkHelper
        )
    case .custom(let parentID):
        guard let parentMode = customModeStore.mode(id: parentID) else { return .none }
        return ResolvedParentComposition(
            instructions: parentMode.instructions,
            toneInstructionLine: parentMode.toneInstructionLine,
            isHomeworkDerived: parentMode.isHomeworkDerived
        )
    case nil:
        return .none
    }
}

/// Flattens a custom mode's definition exactly once, at the moment it's
/// created or edited in Settings — never re-derived from `parent` at
/// chat time. See `Docs/Decisions/Phase17-Custom-Assistant-Modes.md`.
///
/// Reading a built-in parent's instructions/tone here is the *only*
/// place a custom mode's composition touches `AssistantMode.systemPrompt`
/// or `ResponseToneSettingsStore` — once copied down, a later change to
/// the built-in's tone setting does not retroactively change any custom
/// mode already derived from it, by design (a copy, not a live link).
/// Pure and synchronous, so a SwiftUI view can call it directly to show
/// a live preview as the person changes the parent/tone picker, before
/// ever pressing Save.
nonisolated func composeMode(
    id: UUID,
    title: String,
    description: String,
    ownInstructionsAddition: String,
    ownTone: ResponseToneStyle,
    parent: ModeReference?,
    customModeStore: CustomModeStore,
    toneSettings: ResponseToneSettingsStore = ResponseToneSettingsStore()
) -> CustomModeDefinition {
    let base = resolveParentComposition(parent, customModeStore: customModeStore, toneSettings: toneSettings)

    let trimmedOwnInstructions = ownInstructionsAddition.trimmingCharacters(in: .whitespacesAndNewlines)
    let instructions = [base.instructions, trimmedOwnInstructions]
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")

    // Only the tone *description* is merged here — never the fixed
    // subordination/gate sentence, which `ChatRuntimeCoordinator` wraps
    // around whatever this resolves to, exactly once, at the point it's
    // actually injected into a system prompt.
    let toneInstructionLine = mergedToneInstructionLine(parentLine: base.toneInstructionLine, ownTone: ownTone)

    return CustomModeDefinition(
        id: id,
        title: title,
        description: description,
        instructions: instructions,
        toneInstructionLine: toneInstructionLine,
        ownInstructionsAddition: trimmedOwnInstructions,
        ownTone: ownTone,
        parent: parent,
        isHomeworkDerived: base.isHomeworkDerived
    )
}

/// Unified display/reference shape for any mode — the 3 fixed built-ins
/// and any number of custom modes — so Settings' Modes list and the mode
/// picker iterate over one array instead of two separate code paths.
nonisolated struct ModeDefinition: Identifiable, Equatable, Sendable {
    let id: ModeReference
    let title: String
    let description: String
    /// `true` for the 3 built-in modes: title, description, and base
    /// instructions are fixed Swift code and can never be edited or
    /// removed from Settings. Tone stays independently user-editable for
    /// every mode, built-in or custom, through its own existing control
    /// — `isImmutable` only ever gates identity/removal, never tone.
    let isImmutable: Bool
    let parent: ModeReference?
    let isHomeworkDerived: Bool

    static func allModes(customModeStore: CustomModeStore) -> [ModeDefinition] {
        let builtIns = AssistantMode.allCases.map { mode in
            ModeDefinition(
                id: .builtIn(mode),
                title: mode.displayName,
                description: mode.description,
                isImmutable: true,
                parent: nil,
                isHomeworkDerived: mode == .homeworkHelper
            )
        }
        let customs = customModeStore.customModes.map { custom in
            ModeDefinition(
                id: .custom(custom.id),
                title: custom.title,
                description: custom.description,
                isImmutable: false,
                parent: custom.parent,
                isHomeworkDerived: custom.isHomeworkDerived
            )
        }
        return builtIns + customs
    }
}

/// The parent's tone line followed by the mode's own tone. A tone the parent
/// already carries is not repeated.
nonisolated func mergedToneInstructionLine(parentLine: String, ownTone: ResponseToneStyle) -> String {
    let ownToneText = parentLine.contains(ownTone.promptInstruction) ? "" : ownTone.promptInstruction
    return [parentLine, ownToneText]
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}
