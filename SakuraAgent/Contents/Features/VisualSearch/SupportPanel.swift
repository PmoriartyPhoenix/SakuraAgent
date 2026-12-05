import Foundation

/// The extra-data panels beside the chat. At most one is ever open as the
/// chat window's slide-out; any of them can also be opened, any number at a
/// time, as its own window — a window never counts as the open slide-out.
nonisolated enum SupportPanel: String, CaseIterable, Identifiable, Equatable, Sendable {
    case map
    case links
    case graph
    case math
    /// The folders `search_documents` is scoped to — a setting more than an answer.
    case folders
    /// The Website Helper's guide: steps grouped by progress. Only offered in that mode.
    case guide

    var id: String { rawValue }

    /// The id of this panel's window scene in `SakuraAgentApp`.
    var windowID: String { "panel-\(rawValue)" }

    /// Folders and the guide edit state that lives in the chat window (its scope, the
    /// shared plan and the chat it messages), so those panels only exist as the slide-out.
    var canOpenAsWindow: Bool { self != .folders && self != .guide }

    var title: String {
        switch self {
        case .map: appString("Map")
        case .links: appString("Links and References")
        case .graph: appString("Search Graph")
        case .math: appString("Math Steps")
        case .folders: appString("Document Folders")
        case .guide: appString("Guide Progress")
        }
    }

    var systemImage: String {
        switch self {
        case .map: "map"
        case .links: "link"
        case .graph: "point.3.connected.trianglepath.dotted"
        case .math: "function"
        case .folders: "folder"
        case .guide: "checklist.checked"
        }
    }
}

/// What a panel action should do: which panel the slide-out shows afterwards,
/// and which panel (if any) should open as a window instead.
nonisolated struct PanelPresentation: Equatable, Sendable {
    var slideOut: SupportPanel?
    var windowToOpen: SupportPanel?
}

/// The rules for where a panel appears. Pure, so they are tested directly.
nonisolated enum PanelPresentationPolicy {
    /// A toolbar button: opens the panel, or closes it if it is already the
    /// open slide-out. In full screen there is no room beside the chat, so the
    /// panel opens as a window and the slide-out is left alone.
    static func toggle(_ panel: SupportPanel, current: SupportPanel?, isFullScreen: Bool) -> PanelPresentation {
        if isFullScreen, panel.canOpenAsWindow { return PanelPresentation(slideOut: current, windowToOpen: panel) }
        return PanelPresentation(slideOut: current == panel ? nil : panel, windowToOpen: nil)
    }

    /// The chat asking for a panel on the user's behalf: never closes one that
    /// is already showing, and replaces whichever other slide-out was open.
    static func open(_ panel: SupportPanel, current: SupportPanel?, isFullScreen: Bool) -> PanelPresentation {
        if isFullScreen, panel.canOpenAsWindow { return PanelPresentation(slideOut: current, windowToOpen: panel) }
        return PanelPresentation(slideOut: panel, windowToOpen: nil)
    }

    /// "Open in Window" on a slide-out: the window takes over, so the
    /// slide-out closes.
    static func detach(_ panel: SupportPanel, current: SupportPanel?) -> PanelPresentation {
        guard panel.canOpenAsWindow else { return PanelPresentation(slideOut: current, windowToOpen: nil) }
        return PanelPresentation(slideOut: current == panel ? nil : current, windowToOpen: panel)
    }
}

/// Posted by the chat when it decides the user's request calls for a panel.
/// A fresh `id` each time so a repeat request for the same panel still fires.
nonisolated struct SupportPanelRequest: Identifiable, Equatable, Sendable {
    let id = UUID()
    let panel: SupportPanel
}

/// Decides which panel a request calls for, from what was asked and what the
/// agents produced. Deterministic keyword rules, like the other agent triggers.
nonisolated enum SupportPanelRequestDetector {
    static func panel(forQuestion question: String, mapPlacesFound: Bool, mathWorkedOut: Bool) -> SupportPanel? {
        let text = question.lowercased()
        // An explicit ask wins over what happened to be produced.
        if containsAny(text, ["keyword graph", "search graph", "keyword web", "graph of the keywords", "キーワードグラフ"]) { return .graph }
        if containsAny(text, ["show me the links", "list the links", "show the links", "show sources", "show me the sources", "show references", "list the references", "リンクを"]) { return .links }
        if containsAny(text, ["how do you do that", "how did you get", "how did you solve", "show your work", "show the steps", "show me the steps", "step by step", "show the proof", "やり方", "途中式"]) { return .math }
        if containsAny(text, ["show me a map", "show me the map", "show the map", "open the map", "map of", "on a map", "地図"]) { return .map }
        // Otherwise the panel the answer itself belongs to.
        if mapPlacesFound { return .map }
        if mathWorkedOut { return .math }
        return nil
    }

    private static func containsAny(_ text: String, _ phrases: [String]) -> Bool {
        phrases.contains { text.contains($0) }
    }
}
