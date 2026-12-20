import Foundation
import ManifoldKit

/// The `find_sheet_music` chat tool. It only searches and describes results; it never downloads.
/// Downloading happens in the Music window after the user confirms the host and size.
final class SheetMusicToolSource: SessionToolSource {
    static let toolName = "find_sheet_music"

    private let finder: SheetMusicFinder
    private let language: @MainActor @Sendable () -> SupportedLanguage

    init(finder: SheetMusicFinder, language: @escaping @MainActor @Sendable () -> SupportedLanguage = { .english }) {
        self.finder = finder
        self.language = language
    }

    func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [ToolDefinition(
            name: Self.toolName,
            description: """
            Find sheet music for a piece. Use when the user asks for the notes, score or sheet music of a \
            piece. It checks free sources first (Mutopia, OpenScore, IMSLP). Results say whether the file can be \
            opened in the Music window or is a link only. Never say a score is free or public domain as a fact: \
            the source says so, it is not verified here.
            """,
            parameters: .object([
                "type": .string("object"),
                "properties": .object([
                    "title": .object(["type": .string("string"), "description": .string("The piece, with the composer if known")]),
                    "instrument": .object([
                        "type": .string("string"),
                        "enum": .array(SheetMusicInstrument.allCases.map { .string($0.rawValue) }),
                        "description": .string("Optional. piano or clarinet")
                    ]),
                    "difficulty": .object([
                        "type": .string("string"),
                        "enum": .array(SheetMusicDifficulty.allCases.map { .string($0.rawValue) }),
                        "description": .string("Optional. Defaults to advanced")
                    ])
                ]),
                "required": .array([.string("title")])
            ])
        )]
    }

    func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        guard toolName == Self.toolName else {
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
        guard
            let json = arguments.data(using: .utf8).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }),
            let title = json["title"] as? String,
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return ToolResult(callId: toolName, content: "Invalid arguments", errorKind: .invalidArguments)
        }
        let request = SheetMusicSearchRequest(
            title: title,
            instrument: (json["instrument"] as? String).flatMap(SheetMusicInstrument.init(rawValue:)),
            difficulty: (json["difficulty"] as? String).flatMap(SheetMusicDifficulty.init(rawValue:)) ?? .advanced
        )
        let outcome = await finder.find(request)
        let languageProvider = language
        let replyLanguage = await MainActor.run { languageProvider() }
        return ToolResult(callId: toolName, content: Self.describe(outcome, language: replyLanguage))
    }

    /// The text the model reads: the untrusted-data notice, then each result with what the app can do with it.
    static func describe(_ outcome: SheetMusicFindOutcome, language: SupportedLanguage) -> String {
        var lines = [SearchResultSanitizer.untrustedContentPreamble(language: language)]
        if outcome.webSearchUnavailable {
            lines.append("Web search is not running right now. The user can open a score file from disk or scan a page instead.")
        }
        for (index, result) in outcome.results.prefix(8).enumerated() {
            lines.append("\(index + 1). \(result.title) — \(result.url.absoluteString)\n   \(accessText(result.access))")
        }
        if outcome.results.isEmpty && !outcome.webSearchUnavailable {
            lines.append(SearchResultSanitizer.noResultsMessage(language: language))
        }
        for page in outcome.sourcePages {
            lines.append("Source search page (opens in the browser): \(page.absoluteString)")
        }
        return lines.joined(separator: "\n\n")
    }

    static func accessText(_ access: SheetMusicAccess) -> String {
        switch access {
        case .download(let kind, let source):
            return "Can be opened in the Music window (\(kind.rawValue) from \(source.displayName)). \(source.licenseNote)"
        case .linkOnly(let reason):
            switch reason {
            case .commercialStore: return "Link only: a store that sells sheet music."
            case .notHTTPS: return "Link only: the address is not secure."
            case .unknownSite: return "Link only: an unfamiliar site, so its license is unknown."
            case .sourceIsLinkOnly: return "Link only: a free-music site whose files are opened in the browser."
            case .notADirectFile: return "Link only: a web page, not a score file."
            }
        }
    }
}
