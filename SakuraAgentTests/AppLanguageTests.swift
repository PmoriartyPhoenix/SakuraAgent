import Testing
import Foundation
import Observation
@testable import SakuraAgent

struct AppLanguageTests {
    @Test func startsWithNoLanguageSoTheSystemOneApplies() {
        #expect(AppLanguage().language == nil)
    }

    @Test func japaneseLooksTheStringUpInJapanese() {
        let appLanguage = AppLanguage()
        appLanguage.set(.japanese)
        #expect(appLanguage.localize("Open settings") == "設定を開きます")
    }

    @Test func englishLooksTheStringUpInEnglishEvenWhenTheSystemIsJapanese() {
        let appLanguage = AppLanguage()
        appLanguage.set(.english)
        #expect(appLanguage.localize("Open settings") == "Open settings")
    }

    @Test func switchingLanguageChangesTheNextLookup() {
        let appLanguage = AppLanguage()
        appLanguage.set(.japanese)
        let inJapanese = appLanguage.localize("Close settings")
        appLanguage.set(.english)
        let inEnglish = appLanguage.localize("Close settings")
        #expect(inJapanese == "設定を閉じます")
        #expect(inEnglish == "Close settings")
    }

    @Test func interpolatedStringsFillTheirValuesInTheChosenLanguage() {
        let appLanguage = AppLanguage()
        appLanguage.set(.japanese)
        #expect(appLanguage.localize("Insert \("x²")") == "x² を挿入します")
    }

    @Test func changingTheLanguageNotifiesObservers() async {
        let appLanguage = AppLanguage()
        await confirmation { changed in
            withObservationTracking {
                _ = appLanguage.language
            } onChange: {
                changed()
            }
            appLanguage.set(.japanese)
        }
    }

    @Test func settingTheSameLanguageAgainDoesNotNotify() async {
        let appLanguage = AppLanguage()
        appLanguage.set(.japanese)
        await confirmation(expectedCount: 0) { changed in
            withObservationTracking {
                _ = appLanguage.language
            } onChange: {
                changed()
            }
            appLanguage.set(.japanese)
        }
    }

    @Test func theSharedInstanceStartsOutAsTheAppsOneAndOnlyLanguageSource() {
        #expect(AppLanguage.shared === AppLanguage.shared)
    }
}
