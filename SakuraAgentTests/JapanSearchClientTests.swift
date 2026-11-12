import Testing
import Foundation
@testable import SakuraAgent

struct JapanSearchClientTests {
    /// Trimmed down from a live response from
    /// `https://jpsearch.go.jp/api/item/search/jps-cross` — field names and
    /// nesting (`list[].common.{title,titleEn,description,linkUrl}`)
    /// confirmed against the real API, not assumed.
    private let fixture = Data("""
    {
      "hit": 2,
      "from": 0,
      "list": [
        {
          "common": {
            "title": "提帯 白地桜牡丹鼓模様",
            "titleEn": "Sash for Waist-Wrap Kimono with Cherry Blossoms",
            "description": "<p>腰巻姿に使われる提帯は主として錦で作られ。<br /></p>",
            "linkUrl": "https://colbase.nich.go.jp/collection_items/tnm/I-3760"
          }
        },
        {
          "common": {
            "title": "日本語のみのタイトル",
            "description": null,
            "linkUrl": "https://example.jp/item/2"
          }
        },
        {
          "common": {
            "title": "Missing link, should be dropped"
          }
        }
      ]
    }
    """.utf8)

    @Test func parsesTitleURLAndStripsHTMLFromTheSnippet() throws {
        let results = try JapanSearchClient.parseResults(from: fixture, maxResults: 10)

        #expect(results.count == 2)
        #expect(results[0].title == "Sash for Waist-Wrap Kimono with Cherry Blossoms")
        #expect(results[0].url == URL(string: "https://colbase.nich.go.jp/collection_items/tnm/I-3760"))
        #expect(!results[0].snippet.contains("<p>"))
        #expect(results[0].snippet.contains("腰巻姿"))
    }

    @Test func fallsBackToTheJapaneseTitleWhenNoEnglishTitleIsPresent() throws {
        let results = try JapanSearchClient.parseResults(from: fixture, maxResults: 10)
        #expect(results[1].title == "日本語のみのタイトル")
    }

    @Test func itemsMissingALinkAreDropped() throws {
        let results = try JapanSearchClient.parseResults(from: fixture, maxResults: 10)
        #expect(!results.contains { $0.title == "Missing link, should be dropped" })
    }

    @Test func maxResultsCapsTheReturnedCount() throws {
        let results = try JapanSearchClient.parseResults(from: fixture, maxResults: 1)
        #expect(results.count == 1)
    }

    @Test func malformedJSONThrows() {
        #expect(throws: (any Error).self) {
            _ = try JapanSearchClient.parseResults(from: Data("not json".utf8), maxResults: 10)
        }
    }
}
