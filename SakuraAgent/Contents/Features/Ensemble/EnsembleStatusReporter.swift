import Foundation
import Observation

/// Steps of Ensemble's second-model check, reported while
/// `EnsembleVerifier` works through them after an assistant turn finishes.
/// Mirrors `SearchActivityStatusPhase`'s shape, generalized beyond web
/// search to Ensemble's own stages.
nonisolated enum EnsembleStatusPhase: Equatable, Sendable {
    case idle
    case thinking
    case checkingMath
    case searchingWeb(query: String)
    case verifyingWithSecondModel
    /// The check agreed with the answer — a quiet, temporary confirmation.
    case confirmed
    /// The check disagreed — `message` is the already-localized correction
    /// text, safe to show as-is (never the raw, un-redacted correct answer
    /// for a Homework Helper turn).
    case disputed(message: String)
}

/// A side channel `EnsembleVerifier` reports into while it checks an
/// assistant's answer, independent of ManifoldKit's chat transcript — which
/// has no hook for a corrective note at all (see
/// `Docs/Decisions/Phase12-Ensemble-Verification.md`). `EnsembleStatusView`
/// observes this directly.
@MainActor
@Observable
final class EnsembleStatusReporter {
    private(set) var phase: EnsembleStatusPhase = .idle
    /// `true` from `beginPanel()` until `endPanel()` — the span in which
    /// the panel agents run before the main model answers.
    private(set) var isPanelRunning = false
    /// Agent contributions so far this panel run, shown live in the
    /// thinking view.
    private(set) var panelNotes: [EnsembleAgentNote] = []

    func beginPanel() {
        isPanelRunning = true
        panelNotes = []
        phase = .thinking
    }

    func append(note: EnsembleAgentNote) {
        panelNotes.append(note)
    }

    func endPanel() {
        isPanelRunning = false
        phase = .idle
    }

    func reportThinking() {
        phase = .thinking
    }

    func reportCheckingMath() {
        phase = .checkingMath
    }

    func reportSearchingWeb(query: String) {
        phase = .searchingWeb(query: query)
    }

    func reportVerifyingWithSecondModel() {
        phase = .verifyingWithSecondModel
    }

    func reportConfirmed() {
        phase = .confirmed
    }

    func reportDisputed(message: String) {
        phase = .disputed(message: message)
    }

    func reset() {
        phase = .idle
    }
}
