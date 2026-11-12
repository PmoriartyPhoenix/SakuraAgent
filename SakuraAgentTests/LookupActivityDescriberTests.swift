import Testing
@testable import SakuraAgent

struct LookupActivityDescriberTests {
    private func describe(
        search: SearchActivityStatusPhase = .idle,
        ensemble: EnsembleStatusPhase = .idle,
        isDictionaryLookupRunning: Bool = false
    ) -> LookupActivityDescription? {
        LookupActivityDescriber.describe(search: search, ensemble: ensemble, isDictionaryLookupRunning: isDictionaryLookupRunning)
    }

    @Test func idleStatusDescribesNothing() {
        #expect(describe() == nil)
        #expect(describe(search: .collapsed(sources: [])) == nil)
        #expect(describe(ensemble: .confirmed) == nil)
    }

    @Test func webSearchPhasesAreTaggedWeb() {
        #expect(describe(search: .searching(query: "sakura"))?.kind == .web)
        #expect(describe(search: .readingResults(siteNames: ["a.com"]))?.kind == .web)
        #expect(describe(search: .writingAnswer)?.kind == .web)
        #expect(describe(search: .searching(query: "sakura"))?.text.contains("sakura") == true)
    }

    @Test func pythonMathIsTaggedLocal() {
        #expect(describe(ensemble: .checkingMath)?.kind == .local)
    }

    @Test func ensembleWebCheckIsTaggedWeb() {
        #expect(describe(ensemble: .searchingWeb(query: "tokyo"))?.kind == .web)
    }

    @Test func dictionaryLookupIsTaggedLocalAndTakesPriority() {
        let description = describe(search: .searching(query: "x"), isDictionaryLookupRunning: true)
        #expect(description?.kind == .local)
    }
}
