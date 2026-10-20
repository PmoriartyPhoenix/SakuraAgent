import Testing
import Foundation
@testable import SakuraAgent

struct KyoikuKanjiCacheTests {
    private func makeCache() -> KyoikuKanjiCache {
        let suiteName = "KyoikuKanjiCacheTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return KyoikuKanjiCache(defaults: defaults)
    }

    @Test func startsWithNoCachedData() {
        let cache = makeCache()
        #expect(cache.kanjiByGrade == nil)
    }

    @Test func setKanjiByGradeCanBeReadBack() {
        let cache = makeCache()
        let value = [1: "漢字", 2: "一二三"]

        cache.setKanjiByGrade(value)

        #expect(cache.kanjiByGrade == value)
    }

    @Test func cumulativeKanjiConcatenatesInGradeOrder() {
        let cache = makeCache()
        cache.setKanjiByGrade([1: "一二", 2: "三四", 3: "五六"])

        #expect(cache.cumulativeKanji(throughGrade: 2) == "一二三四")
        #expect(cache.cumulativeKanji(throughGrade: 3) == "一二三四五六")
    }

    @Test func cumulativeKanjiReturnsNilWhenAnyEarlierGradeIsMissing() {
        let cache = makeCache()
        cache.setKanjiByGrade([1: "一二", 3: "五六"])

        #expect(cache.cumulativeKanji(throughGrade: 3) == nil)
    }

    @Test func cumulativeKanjiReturnsNilWhenNothingHasBeenCached() {
        let cache = makeCache()
        #expect(cache.cumulativeKanji(throughGrade: 1) == nil)
    }

    @Test func clearForgetsPreviouslyCachedData() {
        let cache = makeCache()
        cache.setKanjiByGrade([1: "一二"])

        cache.clear()

        #expect(cache.kanjiByGrade == nil)
    }
}
