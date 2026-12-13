import Foundation
import Testing
@testable import SakuraAgent

struct AppLanguageRestartPlannerTests {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "AppLanguageRestartPlannerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test func aRestartIsNeededOnlyWhenTheLaunchLanguageDiffers() {
        let planner = AppLanguageRestartPlanner(defaults: makeDefaults(), launchLanguageCode: "en", systemLanguageCode: "en")
        #expect(planner.needsRestart(forSelection: .japanese))
        #expect(!planner.needsRestart(forSelection: .english))
        #expect(!planner.needsRestart(forSelection: nil))
    }

    @Test func autoNeedsARestartWhenTheAppLaunchedInAnotherLanguageThanTheSystem() {
        let planner = AppLanguageRestartPlanner(defaults: makeDefaults(), launchLanguageCode: "ja", systemLanguageCode: "en")
        #expect(planner.needsRestart(forSelection: nil))
        #expect(planner.needsRestart(forSelection: .english))
        #expect(!planner.needsRestart(forSelection: .japanese))
    }

    @Test func applyingSetsAndClearsTheLaunchLanguageOverride() {
        let suiteName = "AppLanguageRestartPlannerTests-override-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let planner = AppLanguageRestartPlanner(defaults: defaults, launchLanguageCode: "en", systemLanguageCode: "en")
        planner.applyForNextLaunch(selection: .japanese)
        #expect(defaults.stringArray(forKey: AppLanguageRestartPlanner.appleLanguagesKey) == ["ja"])
        planner.applyForNextLaunch(selection: nil)
        // Only this app's own saved value is checked: the global language list always shows through `object(forKey:)`.
        #expect(defaults.persistentDomain(forName: suiteName)?[AppLanguageRestartPlanner.appleLanguagesKey] == nil)
    }

    @Test func theMergedToneDoesNotRepeatOneTheParentAlreadyHas() {
        let own = ResponseToneStyle.friendlyEncouraging
        #expect(mergedToneInstructionLine(parentLine: own.promptInstruction, ownTone: own) == own.promptInstruction)
        #expect(mergedToneInstructionLine(parentLine: "", ownTone: own) == own.promptInstruction)
        #expect(mergedToneInstructionLine(parentLine: own.promptInstruction, ownTone: .formalProfessional)
                == "\(own.promptInstruction) \(ResponseToneStyle.formalProfessional.promptInstruction)")
    }

    @Test func everySupportedLanguageHasANativeName() {
        #expect(SupportedLanguage.japanese.nativeName == "日本語")
        #expect(SupportedLanguage.english.nativeName == "English")
    }
}

struct RelaunchChatResumeFlagTests {
    @Test func theFlagIsSeenOnceAfterItIsMarked() {
        let suiteName = "RelaunchChatResumeFlagTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let flag = RelaunchChatResumeFlag(defaults: defaults)

        #expect(!flag.consume())
        flag.mark()
        #expect(flag.consume())
        #expect(!flag.consume())
    }
}
