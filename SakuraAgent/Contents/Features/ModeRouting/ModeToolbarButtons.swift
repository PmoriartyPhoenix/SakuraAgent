import Foundation

/// Which mode-specific toolbar buttons the chat window shows for the mode that is actually in
/// effect, so the toolbar follows Auto's detection: General Helper's buttons while it is the
/// mode, Website Helper's the moment a draft resolves to it, Homework Helper's likewise.
/// The buttons every mode shares (attach, history, voice, language, model, settings, ...) are
/// not listed here. Pure, so the rules are tested directly.
nonisolated struct ModeToolbarButtons: Equatable, Sendable {
    /// The helper level menu, Upload Plan, the floating checklist and the Guide panel.
    let websiteHelper: Bool
    /// The page pointer (point things out on a Safari page).
    let pagePointer: Bool
    /// Scan Homework and the Equation Pad.
    let homework: Bool
    /// The document-search folders panel.
    let documentFolders: Bool

    /// A custom mode is chat-only, so it gets none of them even though the built-in mode it was
    /// last based on is still recorded: without this, switching from Website Helper to a custom
    /// mode would keep Website Helper's buttons on screen.
    init(mode: AssistantMode, isCustomModeActive: Bool) {
        guard !isCustomModeActive else {
            websiteHelper = false
            pagePointer = false
            homework = false
            documentFolders = false
            return
        }
        websiteHelper = mode == .websiteHelper
        pagePointer = mode.allowedTools.contains(.pointAtPage)
        homework = mode == .homeworkHelper
        documentFolders = mode.allowedTools.contains(.searchDocuments)
    }
}
