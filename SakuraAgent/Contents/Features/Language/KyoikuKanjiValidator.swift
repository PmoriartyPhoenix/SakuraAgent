import Foundation

/// Sanity-checks a parsed grade->kanji result before it's ever cached or
/// used to restrict a model's output. Exists because this data comes from
/// scraping a web page through an HTML-stripping regex, not a stable typed
/// API — a parsing mismatch should be caught here and discarded rather than
/// silently cached as a wrong, overconfident kanji restriction.
///
/// The per-grade counts below (80/160/200/200/185/181, totalling 1006) are
/// the exact official counts MEXT's own page states for each grade (each
/// grade's kanji list there is followed by a literal "（NN字）" count
/// annotation) and match kanjiapi.dev's grade endpoints exactly. A small ±3
/// tolerance per grade absorbs minor scraping noise (stray punctuation marks
/// that happen to fall in the CJK Unicode range, etc.) without accepting a
/// result that's actually wrong.
nonisolated enum KyoikuKanjiValidator {
    private static let perGradeExactCounts: [Int: Int] = [
        1: 80,
        2: 160,
        3: 200,
        4: 200,
        5: 185,
        6: 181,
    ]
    private static let perGradeTolerance = 3
    private static let expectedTotal = 1006
    private static let totalTolerance = 10

    static func isPlausible(_ gradesToKanji: [Int: String]) -> Bool {
        guard (1...6).allSatisfy({ gradesToKanji[$0]?.isEmpty == false }) else { return false }
        for (grade, exactCount) in perGradeExactCounts {
            guard let count = gradesToKanji[grade]?.count,
                  abs(count - exactCount) <= perGradeTolerance else { return false }
        }
        let total = gradesToKanji.values.reduce(0) { $0 + $1.count }
        return abs(total - expectedTotal) <= totalTolerance
    }
}
