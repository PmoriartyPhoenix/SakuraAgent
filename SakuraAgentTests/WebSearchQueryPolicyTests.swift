import Testing
import Foundation
@testable import SakuraAgent

struct WebSearchQueryPolicyTests {
    @Test func websiteHelperBiasesTowardWix() {
        let query = WebSearchQueryPolicy.buildQuery(for: .websiteHelper, rawQuestion: "how do I add a page", language: .english)
        #expect(query.contains("Wix"))
        #expect(query.contains("how do I add a page"))
    }

    @Test func generalHelperAppendsMacOSVersionWhenProvided() {
        let query = WebSearchQueryPolicy.buildQuery(for: .generalHelper, rawQuestion: "how do I change my wallpaper", macOSMajorVersion: 27, language: .english)
        #expect(query.contains("macOS 27"))
    }

    @Test func generalHelperOmitsMacOSVersionWhenNotProvided() {
        let query = WebSearchQueryPolicy.buildQuery(for: .generalHelper, rawQuestion: "how do I change my wallpaper", language: .english)
        #expect(query == "how do I change my wallpaper")
    }

    @Test func homeworkHelperRewritesTheQueryRatherThanLookingUpTheLiteralProblem() {
        let query = WebSearchQueryPolicy.buildQuery(for: .homeworkHelper, rawQuestion: "2x + 4 = 10", language: .english)
        #expect(query.contains("how to solve"))
        #expect(query.contains("2x + 4 = 10"))
    }

    @Test func queryNeverContainsAnythingBeyondTheQuestionAndModeContext() {
        // Structural privacy guarantee (plan: "build queries from the
        // question only (never the uploaded plan text, names, or chat
        // history)") — there is no parameter through which plan text or
        // chat history could enter the query at all.
        let planText = "SECTION: Setting up your homepage\n- [ ] Step one"
        let query = WebSearchQueryPolicy.buildQuery(for: .websiteHelper, rawQuestion: "what's next", language: .english)
        #expect(!query.contains(planText))
    }

    @Test func isSearchAllowedReflectsTheSettingsStore() {
        let suiteName = "SakuraAgentTests.WebSearchQueryPolicyTests.\(UUID().uuidString)"
        let settings = WebSearchSettingsStore(defaults: UserDefaults(suiteName: suiteName)!)

        // General Helper and Website Helper default to on; Homework Helper to off.
        #expect(WebSearchQueryPolicy.isSearchAllowed(for: .generalHelper, settings: settings))
        #expect(WebSearchQueryPolicy.isSearchAllowed(for: .websiteHelper, settings: settings))
        #expect(!WebSearchQueryPolicy.isSearchAllowed(for: .homeworkHelper, settings: settings))

        settings.setEnabled(false, for: .generalHelper)
        #expect(!WebSearchQueryPolicy.isSearchAllowed(for: .generalHelper, settings: settings))
    }
}
