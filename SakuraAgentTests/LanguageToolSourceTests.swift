import Testing
import Foundation
import ManifoldKit
@testable import SakuraAgent

@MainActor
struct LanguageToolSourceTests {
    private func makeSource() -> (source: LanguageToolSource, controller: LanguagePreferenceController, appLanguage: AppLanguage) {
        let suiteName = "SakuraAgentTests.LanguageToolSourceTests.\(UUID().uuidString)"
        let store = LanguagePreferenceStore(defaults: UserDefaults(suiteName: suiteName)!)
        let appLanguage = AppLanguage()
        let controller = LanguagePreferenceController(detector: InputLanguageDetector(), store: store, appLanguage: appLanguage)
        return (LanguageToolSource(controller: controller), controller, appLanguage)
    }

    private func call(_ source: LanguageToolSource, _ arguments: String) async throws -> ToolResult {
        try await source.resolve(toolName: "set_app_language", arguments: arguments, session: ChatSession())
    }

    @Test func advertisesOneToolWithAJapaneseOrEnglishChoice() async {
        let definitions = await makeSource().source.toolDefinitions(for: ChatSession())
        #expect(definitions.map(\.name) == ["set_app_language"])
    }

    @Test func askingForJapanesePinsJapaneseAcrossTheWholeApp() async throws {
        let (source, controller, appLanguage) = makeSource()
        let result = try await call(source, #"{"language": "japanese"}"#)

        #expect(controller.preference == .manual(.japanese))
        #expect(appLanguage.language == .japanese)
        #expect(result.content.contains("now set to Japanese"))
        #expect(result.content.contains("Write the rest of this reply in Japanese"))
    }

    @Test func askingForEnglishSwitchesBack() async throws {
        let (source, controller, appLanguage) = makeSource()
        _ = try await call(source, #"{"language": "japanese"}"#)
        let result = try await call(source, #"{"language": "english"}"#)

        #expect(controller.preference == .manual(.english))
        #expect(appLanguage.language == .english)
        #expect(result.content.contains("now set to English"))
    }

    @Test func askingForTheLanguageAlreadyInUseSaysSo() async throws {
        let (source, _, _) = makeSource()
        _ = try await call(source, #"{"language": "japanese"}"#)
        let result = try await call(source, #"{"language": "ja"}"#)
        #expect(result.content.contains("already set to Japanese"))
    }

    @Test func languageNamesCodesAndNativeNamesAreAllUnderstood() {
        for name in ["japanese", "Japanese", " ja ", "日本語", "nihongo"] {
            #expect(LanguageToolSource.language(named: name) == .japanese, "\(name)")
        }
        for name in ["english", "EN", "英語", "eigo"] {
            #expect(LanguageToolSource.language(named: name) == .english, "\(name)")
        }
        #expect(LanguageToolSource.language(named: "french") == nil)
    }

    @Test func anUnsupportedLanguageIsInvalidAndChangesNothing() async throws {
        let (source, controller, _) = makeSource()
        let result = try await call(source, #"{"language": "french"}"#)
        #expect(result.errorKind == .invalidArguments)
        #expect(controller.preference == .undetermined)
    }

    @Test func missingOrMalformedArgumentsAreInvalid() async throws {
        let (source, _, _) = makeSource()
        #expect(try await call(source, "{}").errorKind == .invalidArguments)
        #expect(try await call(source, "not json").errorKind == .invalidArguments)
    }

    @Test func anUnknownToolNameIsRejected() async throws {
        let (source, _, _) = makeSource()
        let result = try await source.resolve(toolName: "other", arguments: "{}", session: ChatSession())
        #expect(result.errorKind == .unknownTool)
    }
}
