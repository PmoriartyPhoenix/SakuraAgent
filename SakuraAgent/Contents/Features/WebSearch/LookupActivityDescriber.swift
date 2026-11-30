import Foundation

/// Whether an in-progress lookup goes out to the web or is answered by
/// something running on this Mac (Python math, the dictionary, ...).
nonisolated enum LookupActivityKind: Equatable, Sendable {
    case web
    case local
}

nonisolated struct LookupActivityDescription: Equatable, Sendable {
    let kind: LookupActivityKind
    let text: String
}

/// Collapses the separate status channels (web search progress, Ensemble
/// progress, the dictionary-backed chat triggers) into the single muted line
/// `LookupActivityStatusView` shows, tagged web vs. local so it's always
/// clear where an answer's information is coming from.
nonisolated enum LookupActivityDescriber {
    static func describe(
        search: SearchActivityStatusPhase,
        ensemble: EnsembleStatusPhase,
        isDictionaryLookupRunning: Bool
    ) -> LookupActivityDescription? {
        if isDictionaryLookupRunning {
            return LookupActivityDescription(kind: .local, text: appString("Local lookup: dictionary"))
        }
        switch search {
        case .searching(let query):
            return LookupActivityDescription(kind: .web, text: appString("Web search: \(query)"))
        case .readingResults(let siteNames):
            return LookupActivityDescription(kind: .web, text: appString("Web search: reading \(siteNames.joined(separator: ", "))"))
        case .writingAnswer:
            return LookupActivityDescription(kind: .web, text: appString("Web search: writing the answer"))
        case .collapsed, .idle:
            break
        }
        switch ensemble {
        case .checkingMath:
            return LookupActivityDescription(kind: .local, text: appString("Local lookup: checking math with Python"))
        case .searchingWeb(let query):
            return LookupActivityDescription(kind: .web, text: appString("Web search: checking \(query)"))
        case .idle, .thinking, .verifyingWithSecondModel, .confirmed, .disputed:
            return nil
        }
    }
}
