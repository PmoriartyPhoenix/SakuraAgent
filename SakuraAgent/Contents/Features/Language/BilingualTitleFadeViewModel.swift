import Foundation
import Observation

/// Drives `BilingualTitleFadeView`'s cross-fade loop across every language
/// that has a title in `titles`, in `SupportedLanguage.allCases` order —
/// not hardcoded to exactly two, so adding a case to `SupportedLanguage`
/// and a title for it here extends the cycle with no other change needed.
/// Kept separate from the view so the alternation logic (which language is
/// showing, whether it's still cycling) is unit-testable without rendering
/// SwiftUI or waiting on a real timer (plan: "fade view state logic driven
/// by a testable view model").
@MainActor
@Observable
final class BilingualTitleFadeViewModel {
    /// One title per language this instance cycles through.
    let titles: [SupportedLanguage: String]
    /// The languages that have a title in `titles`, in
    /// `SupportedLanguage.allCases` order — a dictionary's own iteration
    /// order is unstable, so both the cross-fade cycle and the Reduce
    /// Motion stacked fallback read from this instead.
    let orderedLanguages: [SupportedLanguage]

    private(set) var displayedLanguage: SupportedLanguage
    /// Whether the view should keep driving `advanceCycle()` on a timer.
    /// `false` once a language resolves or Reduce Motion is on.
    private(set) var isCycling = false

    init(titles: [SupportedLanguage: String] = [
        .japanese: "さくらエージェント",
        .english: "SakuraAgent",
    ]) {
        precondition(!titles.isEmpty, "BilingualTitleFadeViewModel needs at least one title")
        self.titles = titles
        let ordered = SupportedLanguage.allCases.filter { titles[$0] != nil }
        self.orderedLanguages = ordered
        self.displayedLanguage = ordered[0]
    }

    var visibleTitle: String {
        titles[displayedLanguage] ?? ""
    }

    /// Call whenever the resolved language preference or the Reduce Motion
    /// setting changes. A resolved language always wins and stops cycling,
    /// even mid-fade (falling back to the first ordered language if this
    /// instance has no title for the resolved one); staying `.undetermined`
    /// with Reduce Motion on also stops cycling, so the view can fall back
    /// to a static stacked title (plan: "respect Reduce Motion — switch to
    /// a static stacked title").
    func apply(resolvedLanguage: SupportedLanguage?, reduceMotion: Bool) {
        guard let resolvedLanguage else {
            isCycling = !reduceMotion
            return
        }
        isCycling = false
        displayedLanguage = titles[resolvedLanguage] != nil ? resolvedLanguage : orderedLanguages[0]
    }

    /// Advances one step of the cross-fade loop. The view drives this with
    /// an async `Task.sleep` loop (no Combine timers, per the coding
    /// standard); a no-op once cycling has stopped or there's only one
    /// language to show.
    func advanceCycle() {
        guard isCycling, orderedLanguages.count > 1 else { return }
        let currentIndex = orderedLanguages.firstIndex(of: displayedLanguage) ?? 0
        let nextIndex = (currentIndex + 1) % orderedLanguages.count
        displayedLanguage = orderedLanguages[nextIndex]
    }
}
