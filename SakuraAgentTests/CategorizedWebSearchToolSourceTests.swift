import Testing
@testable import SakuraAgent

struct CategorizedWebSearchToolSourceTests {
    @Test func effectiveQueryAppendsSiteOperatorWhenRestricted() {
        let query = CategorizedWebSearchToolSource.effectiveQuery(for: "how do I add a page", siteRestriction: "wix.com")
        #expect(query == "how do I add a page site:wix.com")
    }

    @Test func effectiveQueryIsUnchangedWithNoRestriction() {
        let query = CategorizedWebSearchToolSource.effectiveQuery(for: "how do I add a page", siteRestriction: nil)
        #expect(query == "how do I add a page")
    }

    @Test func effectiveQueryIsUnchangedForAnEmptyRestriction() {
        let query = CategorizedWebSearchToolSource.effectiveQuery(for: "how do I add a page", siteRestriction: "")
        #expect(query == "how do I add a page")
    }

    @Test func normalizeSiteExtractsHostFromAFullPastedURL() {
        #expect(CategorizedWebSearchToolSource.normalizeSite("https://support.wix.com/en/some-article") == "support.wix.com")
    }

    @Test func normalizeSiteKeepsABareDomainAsIs() {
        #expect(CategorizedWebSearchToolSource.normalizeSite("wix.com") == "wix.com")
    }

    @Test func normalizeSiteTrimsWhitespace() {
        #expect(CategorizedWebSearchToolSource.normalizeSite("  wix.com  ") == "wix.com")
    }

    @Test func normalizeSiteReturnsNilForBlankInput() {
        #expect(CategorizedWebSearchToolSource.normalizeSite("   ") == nil)
    }
}
