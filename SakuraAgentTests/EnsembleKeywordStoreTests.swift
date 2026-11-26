import Testing
import Foundation
@testable import SakuraAgent

struct EnsembleKeywordStoreTests {
    private func makeStore() -> EnsembleKeywordStore {
        let suiteName = "EnsembleKeywordStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return EnsembleKeywordStore(defaults: defaults)
    }

    @Test func startsEmpty() {
        #expect(makeStore().rules.isEmpty)
    }

    @Test func addedKeywordsPersistLowercasedAndTrimmed() {
        let store = makeStore()
        #expect(store.add(keyword: "  Bitcoin Price ", classification: .freshFacts))
        #expect(store.rules.map(\.keyword) == ["bitcoin price"])
        #expect(store.rules.first?.classification == .freshFacts)
    }

    @Test func aBlankKeywordIsRejected() {
        let store = makeStore()
        #expect(!store.add(keyword: "   ", classification: .math))
        #expect(store.rules.isEmpty)
    }

    @Test func addingTheSameKeywordAgainRefilesIt() {
        let store = makeStore()
        store.add(keyword: "tax", classification: .freshFacts)
        store.add(keyword: "TAX", classification: .math)
        #expect(store.rules.count == 1)
        #expect(store.rules.first?.classification == .math)
    }

    @Test func aKeywordCanBeReclassifiedAndRemoved() throws {
        let store = makeStore()
        store.add(keyword: "gdp", classification: .freshFacts)
        let id = try #require(store.rules.first?.id)
        store.setClassification(.complex, for: id)
        #expect(store.rules.first?.classification == .complex)
        store.remove(id: id)
        #expect(store.rules.isEmpty)
    }
}
