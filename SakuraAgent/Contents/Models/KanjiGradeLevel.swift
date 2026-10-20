import Foundation

/// How complex the kanji in a Japanese reply is allowed to be, matching
/// Japan's own kyōiku kanji (教育漢字) elementary-school grade bands — the
/// same bands a Japanese child's own textbooks use. `.juniorHighAndAbove`
/// is unrestricted: the full jōyō kanji (常用漢字) set, ordinary adult
/// writing, with no simplification instruction added to the prompt.
nonisolated enum KanjiGradeLevel: Int, CaseIterable, Sendable, Equatable, Codable {
    case grade1 = 1
    case grade2 = 2
    case grade3 = 3
    case grade4 = 4
    case grade5 = 5
    case grade6 = 6
    case juniorHighAndAbove = 7

    var displayName: String {
        switch self {
        case .grade1: return String(localized: "Grade 1 kanji only")
        case .grade2: return String(localized: "Grade 2 kanji and below")
        case .grade3: return String(localized: "Grade 3 kanji and below")
        case .grade4: return String(localized: "Grade 4 kanji and below")
        case .grade5: return String(localized: "Grade 5 kanji and below")
        case .grade6: return String(localized: "Grade 6 kanji and below")
        case .juniorHighAndAbove: return String(localized: "No restriction (all kanji)")
        }
    }

    /// Appended to a Japanese system prompt to constrain kanji complexity —
    /// `nil` for `.juniorHighAndAbove` since there's nothing to restrict.
    /// Written in Japanese since it's an instruction the model reads
    /// alongside the rest of a Japanese-language system prompt.
    ///
    /// Prefers a literal, real character list from `KyoikuKanjiCache` (the
    /// startup splash's non-blocking fetch — see `KyoikuKanjiFetcher`) over
    /// trusting the model's own knowledge of grade boundaries, since a small
    /// local model has no reliable way to know exactly which kanji belong
    /// to which grade. Falls back to the generic grade-number phrasing when
    /// nothing has been fetched yet (first launch, no network, or every
    /// source failed validation).
    func systemPromptInstruction(kanjiCache: KyoikuKanjiCache = KyoikuKanjiCache()) -> String? {
        guard self != .juniorHighAndAbove else { return nil }
        if let allowedKanji = kanjiCache.cumulativeKanji(throughGrade: rawValue), !allowedKanji.isEmpty {
            return "漢字は次の文字だけを使ってください。それ以外はひらがなで書いてください: \(allowedKanji)"
        }
        return "漢字は小学\(rawValue)年生までに習うものだけを使ってください。それ以外の漢字はひらがなで書いてください。"
    }
}
