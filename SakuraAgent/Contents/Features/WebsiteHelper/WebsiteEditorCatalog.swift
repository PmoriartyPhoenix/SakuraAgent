import Foundation

/// A website builder the Website Helper knows by name, with the address of its login page.
/// The assistant searches for the login page first; the address here is only the fallback for when
/// search is unavailable or finds nothing, so the first step ("go here and sign in") is never
/// skipped. The name also tells the app which editor a guide is about.
nonisolated struct WebsiteEditor: Equatable, Sendable {
    let name: String
    /// Lowercase words that, when a guide mentions them, mean the guide is about this editor.
    let keywords: [String]
    let loginURL: URL
}

nonisolated enum WebsiteEditorCatalog {
    /// Each address was checked to be that service's login page.
    static let editors: [WebsiteEditor] = [
        WebsiteEditor(name: "Wix", keywords: ["wix"], loginURL: URL(string: "https://users.wix.com/signin")!),
        WebsiteEditor(name: "Squarespace", keywords: ["squarespace"], loginURL: URL(string: "https://www.squarespace.com/login")!),
        WebsiteEditor(name: "WordPress.com", keywords: ["wordpress"], loginURL: URL(string: "https://wordpress.com/log-in")!),
        WebsiteEditor(name: "Weebly", keywords: ["weebly"], loginURL: URL(string: "https://www.weebly.com/login")!),
    ]

    /// The editor a guide is about: the one it names most often, or `nil` when it names none.
    /// Ties go to the first in `editors`, so Wix (the app's main target) wins.
    static func detect(in texts: [String]) -> WebsiteEditor? {
        let combined = texts.joined(separator: "\n").lowercased()
        var best: (editor: WebsiteEditor, mentions: Int)?
        for editor in editors {
            let mentions = editor.keywords.reduce(0) { $0 + combined.ranges(of: $1).count }
            if mentions > 0, mentions > (best?.mentions ?? 0) {
                best = (editor, mentions)
            }
        }
        return best?.editor
    }
}
