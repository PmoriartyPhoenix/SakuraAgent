import Testing
import Foundation
@testable import SakuraAgent

struct DictionaryRefreshOutcomeTests {
    @Test func everyDatasetUsesHTTPSSoAppTransportSecurityAllowsIt() {
        for dataset in DictionaryCatalog.all {
            #expect(dataset.gzURL.scheme == "https", "\(dataset.displayName) must use https")
            // ftp.edrdg.org's certificate doesn't match its hostname, so https there fails.
            #expect(dataset.gzURL.host == "www.edrdg.org")
        }
    }

    @Test func onlyUpdatedCountsAsSuccessAndEveryOutcomeHasAMessage() {
        #expect(DictionaryRefreshOutcome.updated(entryCount: 3).isSuccess)
        for failure in [DictionaryRefreshOutcome.downloadFailed, .decompressionFailed, .noEntriesFound] {
            #expect(!failure.isSuccess)
            #expect(!failure.message.isEmpty)
        }
        #expect(DictionaryRefreshOutcome.updated(entryCount: 3).message.contains("3"))
    }
}
