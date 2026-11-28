import Foundation

/// Works out a kanji grade from what a student typed, for the "Auto" grade
/// setting: the lowest grade whose kanji (that grade and below) cover every
/// kanji in the text. Text with no kanji says nothing either way.
nonisolated enum GradeLevelDetector {
    static func kanjiGrade(in text: String, kanjiCache: KyoikuKanjiCache = KyoikuKanjiCache()) -> KanjiGradeLevel? {
        let typedKanji = Set(text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.map { Character($0) })
        guard !typedKanji.isEmpty else { return nil }
        for grade in 1...6 {
            // No list yet (first launch, offline): can't tell, so don't guess.
            guard let allowed = kanjiCache.cumulativeKanji(throughGrade: grade) else { return nil }
            let allowedSet = Set(allowed)
            if typedKanji.isSubset(of: allowedSet), let level = KanjiGradeLevel(rawValue: grade) {
                return level
            }
        }
        return .juniorHighAndAbove
    }
}
