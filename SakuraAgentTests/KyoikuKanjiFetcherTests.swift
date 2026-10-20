import Testing
import Foundation
@testable import SakuraAgent

struct KyoikuKanjiFetcherTests {
    private func makeCache() -> KyoikuKanjiCache {
        let suiteName = "KyoikuKanjiFetcherTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return KyoikuKanjiCache(defaults: defaults)
    }

    @Test func succeedsFromMEXTAndCaches() async {
        let cache = makeCache()
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [
                KyoikuKanjiFetcher.mextURL: .succeed(page: KyoikuKanjiFixtures.validPageMEXTStyle),
            ]),
            cache: cache
        )

        let result = await fetcher.fetchAndCacheIfNeeded()

        #expect(result)
        #expect(cache.kanjiByGrade?[1]?.count == 80)
    }

    @Test func fallsBackToSecondarySourceWhenMEXTFails() async {
        let cache = makeCache()
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [
                KyoikuKanjiFetcher.mextURL: .fail,
                KyoikuKanjiFetcher.secondarySourceURL: .succeed(page: KyoikuKanjiFixtures.validPage),
            ]),
            cache: cache
        )

        let result = await fetcher.fetchAndCacheIfNeeded()

        #expect(result)
        #expect(cache.kanjiByGrade?[1]?.count == 80)
    }

    @Test func returnsFalseAndCachesNothingWhenBothSourcesFail() async {
        let cache = makeCache()
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [:]),
            cache: cache
        )

        let result = await fetcher.fetchAndCacheIfNeeded()

        #expect(!result)
        #expect(cache.kanjiByGrade == nil)
    }

    @Test func rejectsAndFallsThroughWhenAResultParsesButFailsValidation() async {
        let cache = makeCache()
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [
                KyoikuKanjiFetcher.mextURL: .succeed(page: KyoikuKanjiFixtures.incompletePage),
            ]),
            cache: cache
        )

        let result = await fetcher.fetchAndCacheIfNeeded()

        #expect(!result)
        #expect(cache.kanjiByGrade == nil)
    }

    @Test func doesNothingAndReportsSuccessWhenAlreadyCached() async {
        let cache = makeCache()
        cache.setKanjiByGrade([1: "一二"])
        let fetcher = KyoikuKanjiFetcher(
            pageFetcher: FakeKyoikuKanjiPageFetcher(behaviorsByURL: [:]),
            cache: cache
        )

        let result = await fetcher.fetchAndCacheIfNeeded()

        #expect(result)
        #expect(cache.kanjiByGrade?[1] == "一二")
    }
}
