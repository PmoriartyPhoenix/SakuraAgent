import Testing
import Foundation
@testable import SakuraAgent

struct SupportPanelPolicyTests {
    // MARK: - Toolbar button (toggle)

    @Test func aButtonOpensThePanelAsTheSlideOut() {
        #expect(PanelPresentationPolicy.toggle(.math, current: nil, isFullScreen: false) == PanelPresentation(slideOut: .math, windowToOpen: nil))
    }

    @Test func aButtonReplacesWhicheverSlideOutWasOpen() {
        #expect(PanelPresentationPolicy.toggle(.graph, current: .links, isFullScreen: false).slideOut == .graph)
    }

    @Test func pressingTheOpenPanelsButtonClosesIt() {
        #expect(PanelPresentationPolicy.toggle(.links, current: .links, isFullScreen: false) == PanelPresentation(slideOut: nil, windowToOpen: nil))
    }

    @Test func inFullScreenAPanelOpensAsAWindowAndLeavesTheSlideOutAlone() {
        #expect(PanelPresentationPolicy.toggle(.map, current: nil, isFullScreen: true) == PanelPresentation(slideOut: nil, windowToOpen: .map))
        #expect(PanelPresentationPolicy.toggle(.map, current: .links, isFullScreen: true) == PanelPresentation(slideOut: .links, windowToOpen: .map))
    }

    @Test func theFoldersPanelNeverOpensAsAWindow() {
        #expect(PanelPresentationPolicy.toggle(.folders, current: nil, isFullScreen: true) == PanelPresentation(slideOut: .folders, windowToOpen: nil))
        #expect(!SupportPanel.folders.canOpenAsWindow)
        #expect(PanelPresentationPolicy.detach(.folders, current: .folders) == PanelPresentation(slideOut: .folders, windowToOpen: nil))
    }

    // MARK: - The chat opening a panel

    @Test func theChatOpeningAPanelNeverClosesOneThatIsAlreadyShowing() {
        #expect(PanelPresentationPolicy.open(.map, current: .map, isFullScreen: false).slideOut == .map)
    }

    @Test func theChatOpeningAPanelReplacesTheOtherSlideOut() {
        #expect(PanelPresentationPolicy.open(.math, current: .links, isFullScreen: false) == PanelPresentation(slideOut: .math, windowToOpen: nil))
    }

    @Test func theChatOpensAWindowInFullScreen() {
        #expect(PanelPresentationPolicy.open(.math, current: nil, isFullScreen: true) == PanelPresentation(slideOut: nil, windowToOpen: .math))
    }

    // MARK: - Detach

    @Test func detachingTheOpenSlideOutClosesItAndOpensAWindow() {
        #expect(PanelPresentationPolicy.detach(.graph, current: .graph) == PanelPresentation(slideOut: nil, windowToOpen: .graph))
    }

    @Test func aWindowDoesNotCountAsTheOpenSlideOut() {
        // Opening a window for a different panel leaves the current slide-out as it was.
        #expect(PanelPresentationPolicy.detach(.map, current: .links) == PanelPresentation(slideOut: .links, windowToOpen: .map))
    }

    @Test func everyWindowablePanelHasItsOwnWindowID() {
        let ids = SupportPanel.allCases.filter(\.canOpenAsWindow).map(\.windowID)
        #expect(Set(ids).count == ids.count)
        #expect(ids.contains("panel-map") && ids.contains("panel-math"))
        #expect(SupportPanel.allCases.allSatisfy { !$0.title.isEmpty && !$0.systemImage.isEmpty })
    }
}

struct SupportPanelRequestDetectorTests {
    private func panel(_ question: String, map: Bool = false, math: Bool = false) -> SupportPanel? {
        SupportPanelRequestDetector.panel(forQuestion: question, mapPlacesFound: map, mathWorkedOut: math)
    }

    @Test func aMathAnswerOpensTheMathPanel() {
        #expect(panel("what is (x+2)(x+3)", math: true) == .math)
    }

    @Test func aFollowUpAskingHowOpensTheMathPanelEvenWithNoNewMath() {
        #expect(panel("how do you do that?") == .math)
        #expect(panel("show your work") == .math)
        #expect(panel("can you show the steps") == .math)
    }

    @Test func foundPlacesOpenTheMapPanel() {
        #expect(panel("coffee shops near me", map: true) == .map)
        #expect(panel("show me a map of Kyoto") == .map)
    }

    @Test func anExplicitAskBeatsWhatWasProduced() {
        #expect(panel("show me the keyword graph for that", map: true) == .graph)
        #expect(panel("show me the links", math: true) == .links)
    }

    @Test func anOrdinaryQuestionOpensNothing() {
        #expect(panel("what is photosynthesis") == nil)
    }
}

@MainActor
struct SupportPanelStoreTests {
    private let workedOut = EnsembleAgentNote(kind: .math, title: "Python", text: "4", detail: "Result: 4")

    @Test func panelsAreAvailableOnlyWhenTheyHaveSomethingToShow() {
        let store = VisualSearchStore()
        let owner = UUID()
        #expect(SupportPanel.allCases.filter { store.isAvailable($0) } == [.folders])

        store.beginRound(ownerID: owner)
        store.recordSupport(ownerID: owner, notes: [workedOut])
        store.presentMap(ownerID: owner, query: "q", places: [MapPlace(name: "A", address: "B", latitude: 1, longitude: 2)])
        #expect(store.isAvailable(.math))
        #expect(store.isAvailable(.map))
        #expect(!store.isAvailable(.graph))
        #expect(!store.isAvailable(.links))
    }

    @Test func theWorkedOutNoteSurvivesAFollowUpTurnWithNoMath() {
        let store = VisualSearchStore()
        let owner = UUID()
        store.beginRound(ownerID: owner)
        store.recordSupport(ownerID: owner, notes: [workedOut])
        store.recordSupport(ownerID: owner, notes: [EnsembleAgentNote(kind: .model, title: "qwen", text: "hi")])
        #expect(store.latestWorkedOutNote == workedOut)
    }

    @Test func requestingAPanelPostsAFreshRequestEachTime() {
        let store = VisualSearchStore()
        let owner = UUID()
        store.requestPanel(.map, ownerID: owner)
        let first = store.panelRequest
        store.requestPanel(.map, ownerID: owner)
        #expect(store.panelRequest != first)
        #expect(store.panelRequest?.panel == .map)
        #expect(store.panelRequestOwnerID == owner)
    }
}
