import Foundation

/// What a matched trigger actually does. Generalizes past translation —
/// `instruction` is a one-sentence imperative handed to the LLM as its task
/// ("Translate the given text into natural Japanese.", "Given an English
/// word or phrase, give its kanji, reading, and meaning."), so a custom
/// trigger the user describes in plain language slots into the exact same
/// shape as the built-ins.
nonisolated struct ChatTriggerAction: Codable, Equatable, Sendable {
    /// Shown in the banner and in Settings, e.g. "Translate to Japanese".
    var summary: String
    var instruction: String
}

/// Distinguishes the two built-in families from a user's own custom
/// trigger — `MainChatWindowView` branches on this (translate vs. kanji
/// lookup have different mode-aware behavior; see `ChatTriggerDetector`'s
/// header), while `custom` ones all run through the one generic
/// instruction-following path.
nonisolated enum ChatTriggerKind: String, Codable, Equatable, Sendable {
    case translate
    case kanjiLookup
    /// Tests the models, cloud connectors, internet and web search instead
    /// of transforming text — see `StatusCheckRunner`.
    case statusCheck
    /// Shows the last status check's results again (running one first if
    /// none has been run yet) — nothing is sent to a model.
    case statusCheckResults
    case custom
}

nonisolated struct ChatTrigger: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    /// Several accepted phrases per trigger — built-ins list an English, a
    /// kana/kanji, and a romaji phrasing (romaji has no single correct
    /// spelling, so common variants are listed literally rather than
    /// fuzzy-matched). Matching is case-insensitive (`ChatTriggerDetector`).
    var phrases: [String]
    var action: ChatTriggerAction
    /// Built-ins can be updated (their phrases/instruction are fixed in
    /// code, not user-editable) but never removed from Settings; only
    /// `isBuiltIn == false` triggers show a delete control.
    var isBuiltIn: Bool
    var kind: ChatTriggerKind
}

// `nonisolated`: an extension doesn't inherit isolation from the original
// type declaration (`nonisolated struct ChatTrigger` above) — left
// unannotated, this module's default (`MainActor`) would apply here
// instead, making these constants unusable from the `nonisolated` call
// sites (`ChatTriggerSettingsStore`, etc.) that need them.
nonisolated extension ChatTrigger {
    static let translateToJapanese = ChatTrigger(
        id: UUID(uuidString: "6E1F6F3C-2A6D-4B9E-9F3A-000000000001")!,
        phrases: [
            "translate to japanese", "convert to japanese",
            "日本語に変換", "日本語に翻訳して",
            "nihongo honyaku", "nihongo ni honyaku",
            "nihongo onegaishimasu", "nihongo onegaishimas", "nihongo de onegaishimasu",
        ],
        action: ChatTriggerAction(
            summary: String(localized: "Translate to Japanese"),
            instruction: "Translate the given text into natural Japanese."
        ),
        isBuiltIn: true,
        kind: .translate
    )

    static let translateToEnglish = ChatTrigger(
        id: UUID(uuidString: "6E1F6F3C-2A6D-4B9E-9F3A-000000000002")!,
        phrases: [
            "translate to english", "convert to english",
            "英語に変換", "英語に翻訳して",
            "eigo honyaku", "eigo ni honyaku",
            "eigo onegaishimasu", "eigo onegaishimas", "eigo de onegaishimasu",
        ],
        action: ChatTriggerAction(
            summary: String(localized: "Translate to English"),
            instruction: "Translate the given text into natural English."
        ),
        isBuiltIn: true,
        kind: .translate
    )

    /// "What's the kanji for freedom?" / "look up 自由" — see
    /// `ChatTriggerDetector`'s header for why this is `kind: .kanjiLookup`
    /// rather than `.translate`: the mode-aware branch in
    /// `MainChatWindowView` only applies to this one.
    static let kanjiLookup = ChatTrigger(
        id: UUID(uuidString: "6E1F6F3C-2A6D-4B9E-9F3A-000000000003")!,
        phrases: [
            "look up", "lookup", "kanji for", "what is the kanji for", "what's the kanji for",
            "調べて", "を調べて", "shirabete",
        ],
        action: ChatTriggerAction(
            summary: String(localized: "Look up the kanji"),
            instruction: "Given an English word or phrase, or a Japanese word, give its kanji, reading, and meaning. If given kanji or a Japanese word already, give its reading and meaning."
        ),
        isBuiltIn: true,
        kind: .kanjiLookup
    )

    /// "status check" — runs `StatusCheckRunner`; the instruction below is
    /// only a description, nothing is sent to a model.
    static let statusCheck = ChatTrigger(
        id: UUID(uuidString: "6E1F6F3C-2A6D-4B9E-9F3A-000000000004")!,
        phrases: [
            "status check", "check status", "run a status check", "run status check",
            "system check", "health check", "check your status", "check connections",
            "ステータス確認", "状態確認", "接続確認",
            "sutetasu kakunin", "joutai kakunin", "setsuzoku kakunin",
        ],
        action: ChatTriggerAction(
            summary: String(localized: "Run a status check"),
            instruction: "Check whether the local and cloud models, the internet and web search are working."
        ),
        isBuiltIn: true,
        kind: .statusCheck
    )

    static let statusCheckResults = ChatTrigger(
        id: UUID(uuidString: "6E1F6F3C-2A6D-4B9E-9F3A-000000000005")!,
        phrases: [
            "status check results", "show status check results", "status results",
            "show status results", "check results", "last status check",
            "ステータス確認の結果", "状態確認の結果", "sutetasu kakunin kekka",
        ],
        action: ChatTriggerAction(
            summary: String(localized: "Show the status check results"),
            instruction: "Show the results of the last status check."
        ),
        isBuiltIn: true,
        kind: .statusCheckResults
    )

    /// The name this trigger goes by when the model calls it as a tool
    /// (`DeterministicToolSource`). Built-ins have fixed names; a custom
    /// trigger's is derived from its summary, plus the start of its ID so two
    /// similarly named triggers never collide.
    var toolName: String {
        switch id {
        case Self.translateToJapanese.id: return "translate_to_japanese"
        case Self.translateToEnglish.id: return "translate_to_english"
        case Self.kanjiLookup.id: return "look_up_kanji"
        case Self.statusCheck.id: return "run_status_check"
        case Self.statusCheckResults.id: return "show_status_check_results"
        default:
            let slug = action.summary.lowercased()
                .map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
                .split(separator: "_", omittingEmptySubsequences: true).joined(separator: "_")
            return "custom_\(slug.prefix(30))_\(id.uuidString.prefix(4).lowercased())"
        }
    }

    /// Whether the tool takes a piece of text to act on (translations,
    /// lookups, custom triggers) or none at all (the status checks).
    var toolTakesText: Bool {
        kind != .statusCheck && kind != .statusCheckResults
    }

    static let builtIns: [ChatTrigger] = [.translateToJapanese, .translateToEnglish, .kanjiLookup, .statusCheck, .statusCheckResults]
}
