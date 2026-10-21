import Foundation

/// Shared HTML fixtures for `KyoikuKanjiParser`/`KyoikuKanjiValidator`/
/// `KyoikuKanjiFetcher` tests. Doesn't need real kanji — `KyoikuKanjiParser`
/// only cares that characters fall in the CJK Unified Ideographs range, so a
/// single repeated character per grade, repeated to land inside
/// `KyoikuKanjiValidator`'s accepted range, is enough to exercise the real
/// parse-then-validate pipeline end to end.
enum KyoikuKanjiFixtures {
    /// `KyoikuKanjiValidator`'s own exact official counts — matches both
    /// MEXT's own per-grade "（NN字）" annotations and kanjiapi.dev's grade
    /// endpoints.
    static let officialPerGradeCounts: [Int: Int] = [1: 80, 2: 160, 3: 200, 4: 200, 5: 185, 6: 181]

    private static func block(grade: Int, count: Int, kanji: Character) -> String {
        "<h2>Grade \(grade)</h2><p>\(String(repeating: kanji, count: count))</p>"
    }

    /// Parses to a result `KyoikuKanjiValidator.isPlausible` accepts.
    static let validPage: String = {
        officialPerGradeCounts.sorted { $0.key < $1.key }
            .map { block(grade: $0.key, count: $0.value, kanji: "漢") }
            .joined()
    }()

    /// Parses to a result that's missing grades 4-6 entirely, which
    /// `KyoikuKanjiValidator.isPlausible` rejects.
    static let incompletePage: String = {
        let counts: [Int: Int] = [1: 80, 2: 160, 3: 200]
        return counts.sorted { $0.key < $1.key }
            .map { block(grade: $0.key, count: $0.value, kanji: "漢") }
            .joined()
    }()

    /// MEXT-style kanji-numeral headings instead of "Grade N", same counts
    /// as `validPage`.
    static let validPageMEXTStyle: String = {
        let numerals: [Int: String] = [1: "一", 2: "二", 3: "三", 4: "四", 5: "五", 6: "六"]
        return officialPerGradeCounts.sorted { $0.key < $1.key }
            .map { grade, count in
                "<h2>第\(numerals[grade]!)学年</h2><p>\(String(repeating: "漢" as Character, count: count))</p>"
            }
            .joined()
    }()

    /// A kanjiapi.dev grade endpoint's JSON body: a plain array of that
    /// grade's kanji.
    static func kanjiAPIGradeJSON(count: Int, kanji: Character = "漢") -> String {
        let characters = Array(repeating: "\"\(kanji)\"", count: count).joined(separator: ",")
        return "[\(characters)]"
    }
}
