import Testing
import Foundation
@testable import SakuraAgent

struct OllamaInstalledModelListerTests {
    @Test func parsesNamesAndSizesFromTags() {
        let json = #"{"models":[{"name":"qwen3:4b","size":2500000000},{"name":"llama3.2:1b","size":1300000000}]}"#
        let models = OllamaInstalledModelLister.parse(Data(json.utf8))
        #expect(models == [InstalledModel(name: "qwen3:4b", sizeBytes: 2_500_000_000), InstalledModel(name: "llama3.2:1b", sizeBytes: 1_300_000_000)])
    }

    @Test func malformedDataParsesToNothing() {
        #expect(OllamaInstalledModelLister.parse(Data("nope".utf8)).isEmpty)
    }
}
