import Foundation
import Testing
@testable import SakuraAgent

struct ResponseToneStyleTests {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "ResponseToneStyleTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test func theDefaultToneIsFriendlyAndEncouraging() {
        let store = ResponseToneSettingsStore(defaults: makeDefaults())
        for mode in AssistantMode.allCases {
            #expect(store.tone(for: mode) == .friendlyEncouraging)
        }
        #expect(ResponseToneStyle.defaultTone.promptInstruction == "Sound warm, friendly, and encouraging.")
    }

    @Test func noToneIsNamedDefault() {
        #expect(!ResponseToneStyle.allCases.contains { $0.displayName == "Default" })
        #expect(ResponseToneStyle.allCases.allSatisfy { !$0.promptInstruction.isEmpty })
    }

    @Test func aSavedToneIsKeptAndTheOldStandardValueBecomesTheDefault() throws {
        let defaults = makeDefaults()
        let store = ResponseToneSettingsStore(defaults: defaults)
        store.setTone(.playfulLighthearted, for: .generalHelper)
        #expect(store.tone(for: .generalHelper) == .playfulLighthearted)

        defaults.set("standard", forKey: "SakuraAgent.ResponseTone.\(AssistantMode.websiteHelper.rawValue)")
        #expect(store.tone(for: .websiteHelper) == .friendlyEncouraging)

        let decoded = try JSONDecoder().decode(ResponseToneStyle.self, from: Data(#""standard""#.utf8))
        #expect(decoded == .friendlyEncouraging)
        let known = try JSONDecoder().decode(ResponseToneStyle.self, from: Data(#""directConcise""#.utf8))
        #expect(known == .directConcise)
    }
}
