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
    /// This constrains *how a response is shaped* — which kanji it's
    /// allowed to use — for every kind of output this app produces from
    /// the generated text, not just the chat bubble: `ReadAloudPostGenerationTask`/
    /// `ChatReplySpeaker` speak whatever text generation already produced,
    /// so a grade-constrained reply is grade-constrained when read aloud
    /// too, with no separate audio-specific handling needed here.
    ///
    /// Prefers a literal, real character list from `KyoikuKanjiCache` (the
    /// startup splash's non-blocking fetch — see `KyoikuKanjiFetcher`) over
    /// trusting the model's own knowledge of grade boundaries, since a small
    /// local model has no reliable way to know exactly which kanji belong
    /// to which grade. Falls back to the generic grade-number phrasing when
    /// nothing has been fetched yet (first launch, no network, or every
    /// source failed validation).
    ///
    /// When KANJIDIC2 (`DictionaryLookupStore`, a separate opt-in dataset —
    /// reference data, not a style constraint; see that type's header) has
    /// been indexed, each kanji is listed with its reading and meaning
    /// instead of as a bare character run — genuinely useful reference
    /// data for the model (consistent, correct readings), not just a
    /// restatement of the constraint itself. Falls back to the bare list,
    /// exactly today's behavior, whenever KANJIDIC2 is off or any kanji in
    /// the list doesn't resolve.
    func systemPromptInstruction(kanjiCache: KyoikuKanjiCache = KyoikuKanjiCache(), dictionary: DictionaryLookupStore = DictionaryLookupStore()) -> String? {
        guard self != .juniorHighAndAbove else { return nil }
        guard let allowedKanji = kanjiCache.cumulativeKanji(throughGrade: rawValue), !allowedKanji.isEmpty else {
            return "漢字は小学\(rawValue)年生までに習うものだけを使ってください。それ以外の漢字はひらがなで書いてください。"
        }
        if let enriched = Self.enrichedKanjiList(allowedKanji, dictionary: dictionary) {
            return "漢字は次の文字だけを使ってください。それ以外はひらがなで書いてください。各漢字の読み方と意味: \(enriched)"
        }
        return "漢字は次の文字だけを使ってください。それ以外はひらがなで書いてください: \(allowedKanji)"
    }

    /// `nil` when KANJIDIC2 isn't enabled/indexed yet, or doesn't cover
    /// every kanji in `kanji` — callers fall back to the bare character
    /// list rather than show a partially-enriched, confusing instruction.
    private static func enrichedKanjiList(_ kanji: String, dictionary: DictionaryLookupStore) -> String? {
        let entries: [String] = kanji.compactMap { character in
            guard let entry = dictionary.lookup(String(character)).first(where: { $0.source == .kanjidic }) else { return nil }
            let meaning = entry.glosses.first ?? ""
            return "\(character)(\(entry.reading)/\(meaning))"
        }
        guard entries.count == kanji.count else { return nil }
        return entries.joined(separator: " ")
    }
}
