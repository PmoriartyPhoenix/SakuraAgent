import Foundation

/// Sanity-checks a parsed grade->kanji result before it's ever cached or
/// used to restrict a model's output. Exists because this data comes from
/// scraping a web page through an HTML-stripping regex, not a stable typed
/// API — a parsing mismatch should be caught here and discarded rather than
/// silently cached as a wrong, overconfident kanji restriction.
///
/// The per-grade counts below (80/160/200/202/193/191, totalling 1026) are
/// the exact official counts of the current curriculum table (2017
/// revision, in full effect since 2020-04-01), confirmed via web research:
/// the 2017 revision added 25 prefecture-name kanji to grade 4 and moved 32
/// other kanji between grades, which is why an earlier, pre-2017-aware
/// check against kanji-link.com's listing (also 1026 total, same per-grade
/// split) disagreed with a stale summarized read of MEXT's own page (which
/// turned out to reflect the superseded 1989–2016 table, 1,006 kanji).
/// A small ±3 tolerance per grade absorbs minor scraping noise (stray
/// punctuation marks that happen to fall in the CJK Unicode range, etc.)
/// without accepting a result that's actually wrong.
nonisolated enum KyoikuKanjiValidator {
    private static let perGradeExactCounts: [Int: Int] = [
        1: 80,
        2: 160,
        3: 200,
        4: 202,
        5: 193,
        6: 191,
    ]
    private static let perGradeTolerance = 3
    private static let expectedTotal = 1026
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
