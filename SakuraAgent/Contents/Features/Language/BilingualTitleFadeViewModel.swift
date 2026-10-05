import Foundation
import Observation

/// Drives `BilingualTitleFadeView`'s cross-fade loop. Kept separate from the
/// view so the alternation logic (which form is showing, whether it's still
/// cycling) is unit-testable without rendering SwiftUI or waiting on a real
/// timer (plan: "fade view state logic driven by a testable view model").
@MainActor
@Observable
final class BilingualTitleFadeViewModel {
    nonisolated enum DisplayedForm: Equatable {
        case japanese
        case english
    }

    let japaneseTitle: String
    let englishTitle: String

    private(set) var displayedForm: DisplayedForm = .english
    /// Whether the view should keep driving `advanceCycle()` on a timer.
    /// `false` once a language resolves or Reduce Motion is on.
    private(set) var isCycling = false

    init(japaneseTitle: String = "さくらエージェント", englishTitle: String = "SakuraAgent") {
        self.japaneseTitle = japaneseTitle
        self.englishTitle = englishTitle
    }

    var visibleTitle: String {
        displayedForm == .japanese ? japaneseTitle : englishTitle
    }

    /// Call whenever the resolved language preference or the Reduce Motion
    /// setting changes. A resolved language always wins and stops cycling,
    /// even mid-fade; staying `.undetermined` with Reduce Motion on also
    /// stops cycling, so the view can fall back to a static stacked title
    /// (plan: "respect Reduce Motion — switch to a static stacked title").
    func apply(resolvedLanguage: SupportedLanguage?, reduceMotion: Bool) {
        guard let resolvedLanguage else {
            isCycling = !reduceMotion
            return
        }
        isCycling = false
        displayedForm = resolvedLanguage == .japanese ? .japanese : .english
    }

    /// Advances one step of the cross-fade loop. The view drives this with
    /// an async `Task.sleep` loop (no Combine timers, per the coding
    /// standard); a no-op once cycling has stopped.
    func advanceCycle() {
        guard isCycling else { return }
        displayedForm = displayedForm == .japanese ? .english : .japanese
    }
}
