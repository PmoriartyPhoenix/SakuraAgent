import Testing
import Foundation
@testable import SakuraAgent

struct KanjiGradeLevelTests {
    private func makeEmptyCache() -> KyoikuKanjiCache {
        let suiteName = "KanjiGradeLevelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return KyoikuKanjiCache(defaults: defaults)
    }

    @Test func gradesOneThroughSixHaveARestrictionInstructionMentioningTheirGradeWhenNoCacheDataIsAvailable() {
        let cache = makeEmptyCache()
        for grade in KanjiGradeLevel.allCases where grade != .juniorHighAndAbove {
            let instruction = grade.systemPromptInstruction(kanjiCache: cache)
            #expect(instruction != nil)
            #expect(instruction!.contains("\(grade.rawValue)年生"))
        }
    }

    @Test func juniorHighAndAboveHasNoInstructionToAppend() {
        #expect(KanjiGradeLevel.juniorHighAndAbove.systemPromptInstruction() == nil)
    }

    @Test func everyCaseHasANonEmptyDisplayName() {
        for level in KanjiGradeLevel.allCases {
            #expect(!level.displayName.isEmpty)
        }
    }
}

struct KanjiGradeLevelStoreTests {
    private func makeStore() -> KanjiGradeLevelStore {
        let suiteName = "KanjiGradeLevelStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return KanjiGradeLevelStore(defaults: defaults)
    }

    @Test func defaultsToUnrestricted() {
        let store = makeStore()
        #expect(store.gradeLevel == .juniorHighAndAbove)
    }

    @Test func settingAGradeLevelPersistsAndIsReadBack() {
        let store = makeStore()

        store.gradeLevel = .grade3

        #expect(store.gradeLevel == .grade3)
    }
}
