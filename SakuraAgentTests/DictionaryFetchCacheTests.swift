import Testing
import Foundation
@testable import SakuraAgent

struct DictionaryFetchCacheTests {
    private func makeCache() -> DictionaryFetchCache {
        let suiteName = "DictionaryFetchCacheTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return DictionaryFetchCache(defaults: defaults)
    }

    @Test func jmdictIsAlwaysEnabledAndCannotBeDisabled() {
        let cache = makeCache()
        #expect(cache.isEnabled(.jmdict))
        cache.setEnabled(false, for: .jmdict)
        #expect(cache.isEnabled(.jmdict))
    }

    @Test func optInDatasetsStartDisabled() {
        let cache = makeCache()
        #expect(!cache.isEnabled(.jmnedict))
        #expect(!cache.isEnabled(.kanjidic))
    }

    @Test func enablingAndDisablingAnOptInDatasetPersists() {
        let cache = makeCache()
        cache.setEnabled(true, for: .jmnedict)
        #expect(cache.isEnabled(.jmnedict))

        cache.setEnabled(false, for: .jmnedict)
        #expect(!cache.isEnabled(.jmnedict))
    }

    @Test func neverFetchedIsAlwaysDue() {
        let cache = makeCache()
        #expect(cache.isDue(for: .jmdict))
    }

    @Test func recentlyFetchedIsNotDue() {
        let cache = makeCache()
        cache.setLastFetchedDate(Date(), for: .jmdict)
        #expect(!cache.isDue(for: .jmdict))
    }

    @Test func fetchedOverAWeekAgoIsDue() {
        let cache = makeCache()
        let eightDaysAgo = Date().addingTimeInterval(-8 * 24 * 60 * 60)
        cache.setLastFetchedDate(eightDaysAgo, for: .jmdict)
        #expect(cache.isDue(for: .jmdict))
    }

    @Test func disablingAnOptInDatasetClearsItsLastFetchedDate() {
        let cache = makeCache()
        cache.setEnabled(true, for: .kanjidic)
        cache.setLastFetchedDate(Date(), for: .kanjidic)
        #expect(!cache.isDue(for: .kanjidic))

        cache.setEnabled(false, for: .kanjidic)
        #expect(cache.lastFetchedDate(for: .kanjidic) == nil)
    }
}
