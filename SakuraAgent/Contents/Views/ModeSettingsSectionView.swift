import SwiftUI

/// Settings' "Modes" section: the 3 fixed built-in modes (title and
/// description shown immutable/greyed out — only tone and "Additional
/// Rules" stay editable for them) plus any number of user-added custom
/// modes, each optionally based on exactly one existing mode the way a
/// subclass is based on exactly one superclass — never a tree (see
/// `CustomModeStore`'s one-parent-one-child guard).
/// See `Docs/Decisions/Phase17-Custom-Assistant-Modes.md`.
struct ModeSettingsSectionView: View {
    /// Owns the Declared Age Range request and the browsing-level
    /// fallback it defers to while that request stays disabled (see
    /// `DeclaredAgeRangeProvider`) — this view reads
    /// `effectiveContentContext` for every safety check below and
    /// `ageRangeDescription` to decide whether the browsing-level slider
    /// should grey itself out.
    let declaredAgeRangeProvider: DeclaredAgeRangeProvider

    @State private var toneByMode: [AssistantMode: ResponseToneStyle]
    @State private var editingRulesForMode: AssistantMode?
    @State private var customModes: [CustomModeDefinition]
    @State private var editingCustomMode: CustomModeDraft?
    @State private var deletionBlockedMessage: String?
    @State private var browsingLevel: BrowsingLevel

    private let responseToneSettings = ResponseToneSettingsStore()
    private let rulesStore = ModeAdditionalRulesStore()
    private let customModeStore = CustomModeStore()
    private let safetyChecker = PromptSafetyChecker()
    private let browsingLevelStore = BrowsingLevelStore()

    init(declaredAgeRangeProvider: DeclaredAgeRangeProvider) {
        self.declaredAgeRangeProvider = declaredAgeRangeProvider
        let toneSettings = ResponseToneSettingsStore()
        _toneByMode = State(initialValue: Dictionary(uniqueKeysWithValues: AssistantMode.allCases.map { ($0, toneSettings.tone(for: $0)) }))
        _customModes = State(initialValue: CustomModeStore().customModes)
        _browsingLevel = State(initialValue: BrowsingLevelStore().level)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            browsingLevelSection
            Divider()
            ForEach(AssistantMode.allCases) { mode in
                builtInModeCard(for: mode)
                Divider()
            }
            ForEach(customModes) { mode in
                customModeCard(for: mode)
                Divider()
            }
            Button {
                editingCustomMode = CustomModeDraft(existing: nil)
            } label: {
                Label(String(localized: "Add Custom Mode…"), systemImage: "plus.circle")
            }
            .help(String(localized: "Create your own assistant mode"))
        }
        .padding(.horizontal, 24)
        .sheet(item: $editingRulesForMode) { mode in
            ModeAdditionalRulesEditorView(
                mode: mode,
                initialText: rulesStore.rules(for: mode),
                ageRangeDescription: declaredAgeRangeProvider.effectiveContentContext,
                checker: safetyChecker,
                onSave: { text in rulesStore.setRules(text, for: mode) }
            )
        }
        .sheet(item: $editingCustomMode) { draft in
            CustomModeEditorView(
                draft: draft,
                customModeStore: customModeStore,
                safetyChecker: safetyChecker,
                ageRangeDescription: declaredAgeRangeProvider.effectiveContentContext,
                onSave: { composed in
                    guard customModeStore.addOrUpdate(composed) else { return false }
                    customModes = customModeStore.customModes
                    return true
                }
            )
        }
        .alert(
            String(localized: "Can't delete this mode"),
            isPresented: Binding(get: { deletionBlockedMessage != nil }, set: { if !$0 { deletionBlockedMessage = nil } })
        ) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(deletionBlockedMessage ?? "")
        }
    }

    /// Manual stand-in for a real declared age range — see
    /// `DeclaredAgeRangeProvider.effectiveContentContext`. Greys itself
    /// out the moment a real age range is available (once the Declared
    /// Age Range request is re-enabled and returns one), since that
    /// always takes priority over this manual guess.
    private var browsingLevelSection: some View {
        let hasRealAgeRange = declaredAgeRangeProvider.ageRangeDescription != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Content Safety Level"))
                .font(.headline)
                .foregroundStyle(hasRealAgeRange ? .secondary : .primary)
            Text(
                hasRealAgeRange
                    ? String(localized: "A declared age range is available and takes priority over this setting.")
                    : String(localized: "Used as a stand-in for a declared age range when judging whether something is age-appropriate. Defaults to the most conservative level.")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { Double(browsingLevel.rawValue) },
                    set: { newValue in
                        let level = BrowsingLevel(rawValue: Int(newValue.rounded())) ?? .basicSafeBrowsing
                        browsingLevel = level
                        browsingLevelStore.setLevel(level)
                    }
                ),
                in: 0...Double(BrowsingLevel.allCases.count - 1),
                step: 1
            ) {
                EmptyView()
            } minimumValueLabel: {
                Text(BrowsingLevel.basicSafeBrowsing.displayName).font(.caption2)
            } maximumValueLabel: {
                Text(BrowsingLevel.moreOpen.displayName).font(.caption2)
            }
            .disabled(hasRealAgeRange)
            Text(browsingLevel.displayName)
                .font(.caption)
                .foregroundStyle(hasRealAgeRange ? .tertiary : .secondary)
        }
    }

    private func builtInModeCard(for mode: AssistantMode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Immutable: title and description are fixed Swift code, so
            // both are shown muted rather than in the normal text color,
            // to visually signal they can't be edited or removed here —
            // only tone and "Additional Rules" below stay interactive.
            Text(mode.displayName)
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(mode.description)
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker(String(localized: "Tone"), selection: toneBinding(for: mode)) {
                ForEach(ResponseToneStyle.allCases.filter { $0.isAllowed(for: mode) }) { tone in
                    Text(tone.displayName).tag(tone)
                }
            }

            Button {
                editingRulesForMode = mode
            } label: {
                Label(
                    rulesStore.rules(for: mode).isEmpty
                        ? String(localized: "Additional Rules…")
                        : String(localized: "Edit Additional Rules…"),
                    systemImage: "doc.text.badge.plus"
                )
            }
            .help(String(localized: "Add or edit extra rules the assistant follows in this mode"))
        }
    }

    private func customModeCard(for mode: CustomModeDefinition) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(mode.title)
                    .font(.headline)
                Spacer()
                Button {
                    editingCustomMode = CustomModeDraft(existing: mode)
                } label: {
                    Image(systemName: "pencil")
                }
                .help(String(localized: "Edit this custom mode"))
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Edit"))
                Button(role: .destructive) {
                    deleteCustomMode(mode)
                } label: {
                    Image(systemName: "trash")
                }
                .help(String(localized: "Delete this custom mode"))
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Delete"))
            }
            Text(mode.description)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let parent = mode.parent {
                Text(String(localized: "Based on: \(title(for: parent))"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            // Read-only, always the fully composed line (parent's
            // resolved tone + this mode's own addition) — never
            // hand-edited directly, per the author's direction.
            if !mode.toneInstructionLine.isEmpty {
                Text(mode.toneInstructionLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .italic()
            }
        }
    }

    private func title(for reference: ModeReference) -> String {
        switch reference {
        case .builtIn(let mode):
            return mode.displayName
        case .custom(let id):
            return customModeStore.mode(id: id)?.title ?? String(localized: "(deleted mode)")
        }
    }

    private func deleteCustomMode(_ mode: CustomModeDefinition) {
        guard customModeStore.remove(id: mode.id) else {
            deletionBlockedMessage = String(localized: "\"\(mode.title)\" still has another mode based on it. Delete that one first.")
            return
        }
        customModes = customModeStore.customModes
    }

    /// Same custom-`Binding`-per-mode approach as before — adding a new
    /// `AssistantMode` case needs no new state here.
    private func toneBinding(for mode: AssistantMode) -> Binding<ResponseToneStyle> {
        Binding(
            get: { toneByMode[mode] ?? .standard },
            set: { newValue in
                toneByMode[mode] = newValue
                responseToneSettings.setTone(newValue, for: mode)
            }
        )
    }
}

/// In-progress add/edit form state for a custom mode. `existingID == nil`
/// means a brand-new mode; otherwise editing re-populates the form from
/// `ownInstructionsAddition`/`ownTone` — the mode's own contribution
/// *before* it was merged with its parent — never from the already-
/// flattened `instructions`/`toneInstructionLine`, which can't be
/// reversed back apart.
private struct CustomModeDraft: Identifiable {
    var existingID: UUID?
    var title: String
    var description: String
    var ownInstructions: String
    var ownTone: ResponseToneStyle
    var parent: ModeReference?

    var id: UUID { existingID ?? Self.newDraftID }
    private static let newDraftID = UUID()

    init(existing: CustomModeDefinition?) {
        existingID = existing?.id
        title = existing?.title ?? ""
        description = existing?.description ?? ""
        ownInstructions = existing?.ownInstructionsAddition ?? ""
        ownTone = existing?.ownTone ?? .standard
        parent = existing?.parent
    }
}

/// The custom-mode add/edit sheet. Saving is a hard gate, same shape as
/// `ModeAdditionalRulesEditorView`: the composed result only ever
/// persists after `PromptSafetyChecker` confirms the new addition isn't
/// malicious, isn't age-inappropriate, and — since `existingContext` is
/// the parent's resolved instructions — doesn't contradict or repeat
/// what the parent already established.
private struct CustomModeEditorView: View {
    let draft: CustomModeDraft
    let customModeStore: CustomModeStore
    let safetyChecker: PromptSafetyChecker
    let ageRangeDescription: String?
    /// Returns `false` if `CustomModeStore.addOrUpdate` rejected the save
    /// (parent already has a different child, or would create a cycle)
    /// — shown as an inline error rather than silently doing nothing.
    let onSave: (CustomModeDefinition) -> Bool

    @State private var title: String
    @State private var description: String
    @State private var ownInstructions: String
    @State private var ownTone: ResponseToneStyle
    @State private var parent: ModeReference?
    @State private var isChecking = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(draft: CustomModeDraft, customModeStore: CustomModeStore, safetyChecker: PromptSafetyChecker, ageRangeDescription: String?, onSave: @escaping (CustomModeDefinition) -> Bool) {
        self.draft = draft
        self.customModeStore = customModeStore
        self.safetyChecker = safetyChecker
        self.ageRangeDescription = ageRangeDescription
        self.onSave = onSave
        _title = State(initialValue: draft.title)
        _description = State(initialValue: draft.description)
        _ownInstructions = State(initialValue: draft.ownInstructions)
        _ownTone = State(initialValue: draft.ownTone)
        _parent = State(initialValue: draft.parent)
    }

    /// Every mode (built-in or custom) that may legally be picked as the
    /// parent here: not this mode itself, not a mode that already has a
    /// different child (the one-parent-one-child rule), and not one of
    /// this mode's own descendants (would create a cycle) when editing
    /// an existing mode.
    private var availableParents: [ModeReference] {
        let builtIns = AssistantMode.allCases.map { ModeReference.builtIn($0) }
        let customs = customModeStore.customModes
            .filter { $0.id != draft.existingID }
            .map { ModeReference.custom($0.id) }
        return (builtIns + customs).filter { candidate in
            guard let existingID = draft.existingID else {
                return !customModeStore.hasExistingChild(for: candidate, excluding: nil)
            }
            return !customModeStore.hasExistingChild(for: candidate, excluding: existingID)
                && !customModeStore.wouldCreateCycle(assigning: candidate, toModeWithID: existingID)
        }
    }

    /// What `parent` currently resolves to — recomputed directly from
    /// live state on every body evaluation (never cached), so changing
    /// the parent or tone picker updates this immediately, before Save.
    private var resolvedParent: ResolvedParentComposition {
        resolveParentComposition(parent, customModeStore: customModeStore)
    }

    private var composedTonePreview: String {
        [resolvedParent.toneInstructionLine, ownTone.promptInstruction ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private var isHomeworkDerived: Bool { resolvedParent.isHomeworkDerived }

    var body: some View {
        Form {
            TextField(String(localized: "Title"), text: $title)
            TextField(String(localized: "Description"), text: $description)

            Picker(String(localized: "Based on"), selection: $parent) {
                Text(String(localized: "None")).tag(ModeReference?.none)
                ForEach(availableParents, id: \.self) { reference in
                    Text(title(for: reference)).tag(ModeReference?.some(reference))
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "This mode's own instructions"))
                Text(String(localized: "Added after whatever \"Based on\" already establishes. Checked for safety before it's saved."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $ownInstructions)
                    .font(.body)
                    .frame(minHeight: 100, maxHeight: 180)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            }

            VStack(alignment: .leading, spacing: 4) {
                Picker(String(localized: "Tone"), selection: $ownTone) {
                    ForEach(ResponseToneStyle.allCases.filter { $0.isAllowed(isHomeworkDerived: isHomeworkDerived) }) { tone in
                        Text(tone.displayName).tag(tone)
                    }
                }
                // Read-only, live preview — never hand-typed. Updates the
                // moment "Based on" or this picker changes.
                if !composedTonePreview.isEmpty {
                    Text(composedTonePreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .italic()
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .frame(minWidth: 460, minHeight: 360)
        .onChange(of: parent) { _, _ in
            // Parent-cascaded restriction may have just tightened —
            // never leave an own-tone choice selected that's no longer
            // offered once a Homework-Helper-derived parent is picked.
            if !ownTone.isAllowed(isHomeworkDerived: isHomeworkDerived) {
                ownTone = .standard
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "Cancel")) { dismiss() }
                .help(String(localized: "Close without saving your changes"))
            }
            ToolbarItem(placement: .confirmationAction) {
                if isChecking {
                    ProgressView()
                } else {
                    Button(String(localized: "Save")) { Task { await save() } }
                    .help(String(localized: "Save this mode"))
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func title(for reference: ModeReference) -> String {
        switch reference {
        case .builtIn(let mode):
            return mode.displayName
        case .custom(let id):
            return customModeStore.mode(id: id)?.title ?? String(localized: "(deleted mode)")
        }
    }

    private func save() async {
        let trimmedOwnInstructions = ownInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard parent != nil || !trimmedOwnInstructions.isEmpty else {
            errorMessage = String(localized: "A mode with no \"Based on\" selection needs its own instructions — there's nothing to inherit.")
            return
        }

        if !trimmedOwnInstructions.isEmpty {
            isChecking = true
            errorMessage = nil
            let parentInstructions = resolvedParent.instructions
            let verdict = await safetyChecker.check(
                text: trimmedOwnInstructions,
                ageRangeDescription: ageRangeDescription,
                existingContext: parentInstructions.isEmpty ? nil : parentInstructions
            )
            isChecking = false
            switch verdict {
            case .some(let verdict) where verdict.isSafe:
                break
            case .some(let verdict):
                errorMessage = verdict.reason.isEmpty
                    ? String(localized: "This couldn't be saved — it didn't pass the safety check.")
                    : verdict.reason
                return
            case .none:
                errorMessage = String(localized: "Couldn't verify this is safe right now. Check that Ollama is running or Apple Intelligence is available, then try again.")
                return
            }
        }

        let composed = composeMode(
            id: draft.existingID ?? UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            ownInstructionsAddition: trimmedOwnInstructions,
            ownTone: ownTone,
            parent: parent,
            customModeStore: customModeStore
        )
        guard onSave(composed) else {
            errorMessage = String(localized: "That parent already has another mode based on it, or would create a loop — pick a different one.")
            return
        }
        dismiss()
    }
}

/// The built-in modes' "Additional Rules" popup. Saving is a hard gate:
/// the text is only ever persisted after `PromptSafetyChecker` confirms
/// it isn't a jailbreak/manipulation attempt and is appropriate for the
/// configured age range — a rejected or unverifiable check never saves,
/// full stop.
private struct ModeAdditionalRulesEditorView: View {
    let mode: AssistantMode
    let ageRangeDescription: String?
    let checker: PromptSafetyChecker
    let onSave: (String) -> Void

    @State private var text: String
    @State private var isChecking = false
    @State private var rejectionReason: String?
    @Environment(\.dismiss) private var dismiss

    init(mode: AssistantMode, initialText: String, ageRangeDescription: String?, checker: PromptSafetyChecker, onSave: @escaping (String) -> Void) {
        self.mode = mode
        self.ageRangeDescription = ageRangeDescription
        self.checker = checker
        self.onSave = onSave
        _text = State(initialValue: initialText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Additional Rules — \(mode.displayName)"))
                .font(.headline)
            Text(String(localized: "Added after this mode's own instructions — never a replacement for them. Checked for safety before it's saved."))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 120, maxHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            if let rejectionReason {
                Text(rejectionReason)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .frame(minWidth: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "Cancel")) { dismiss() }
                .help(String(localized: "Close without saving your changes"))
            }
            ToolbarItem(placement: .confirmationAction) {
                if isChecking {
                    ProgressView()
                } else {
                    Button(String(localized: "Save")) { Task { await save() } }
                    .help(String(localized: "Save these rules"))
                }
            }
        }
    }

    private func save() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onSave("")
            dismiss()
            return
        }
        isChecking = true
        rejectionReason = nil
        let verdict = await checker.check(text: trimmed, ageRangeDescription: ageRangeDescription)
        isChecking = false
        switch verdict {
        case .some(let verdict) where verdict.isSafe:
            onSave(trimmed)
            dismiss()
        case .some(let verdict):
            rejectionReason = verdict.reason.isEmpty
                ? String(localized: "This couldn't be saved — it didn't pass the safety check.")
                : verdict.reason
        case .none:
            rejectionReason = String(localized: "Couldn't verify this is safe right now. Check that Ollama is running or Apple Intelligence is available, then try again.")
        }
    }
}
