import Foundation

/// Why a result can only be opened in the browser.
nonisolated enum SheetMusicLinkOnlyReason: Equatable, Sendable {
    case commercialStore
    case notHTTPS
    case unknownSite
    /// A known source whose files are not downloaded by the app (OpenScore, IMSLP).
    case sourceIsLinkOnly
    /// A page, not a direct file the app can open.
    case notADirectFile
}

/// What the app may do with a search result.
nonisolated enum SheetMusicAccess: Equatable, Sendable {
    /// A direct file on a trusted host: "Download and open" after the user confirms.
    case download(kind: SheetMusicFileKind, source: SheetMusicSource)
    /// Open in the browser only; the app never downloads or scrapes it.
    case linkOnly(SheetMusicLinkOnlyReason)
}

/// Decides Open versus Link-only for a result URL, using only the URL itself.
nonisolated enum SheetMusicResultClassifier {
    static func classify(_ url: URL) -> SheetMusicAccess {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return .linkOnly(.notHTTPS)
        }
        if SheetMusicCatalog.isCommercial(host: host) { return .linkOnly(.commercialStore) }
        guard let source = SheetMusicCatalog.source(forHost: host) else { return .linkOnly(.unknownSite) }
        guard let prefix = source.downloadPathPrefix else { return .linkOnly(.sourceIsLinkOnly) }
        guard url.path.hasPrefix(prefix), let kind = SheetMusicFileKind.kind(of: url) else {
            return .linkOnly(.notADirectFile)
        }
        return .download(kind: kind, source: source)
    }
}

/// A search result with its decision attached.
nonisolated struct SheetMusicResult: Equatable, Sendable, Identifiable {
    let title: String
    let url: URL
    let snippet: String
    let access: SheetMusicAccess
    var id: URL { url }

    var host: String { url.host?.lowercased() ?? "" }
    var source: SheetMusicSource? { SheetMusicCatalog.source(forHost: host) }

    init(searchResult: SearchResult) {
        title = searchResult.title
        url = searchResult.url
        snippet = searchResult.snippet
        access = SheetMusicResultClassifier.classify(searchResult.url)
    }
}

/// Orders results so public-domain classical sources come first and stores last.
nonisolated enum SheetMusicResultRanker {
    private static let publicDomainHints = ["public domain", "cc0", "creative commons", "free sheet music", "urtext", "mutopia", "imslp", "openscore"]
    private static let copyrightHints = ["buy", "purchase", "$", "add to cart", "subscribe", "premium", "pop", "chart-topping"]

    static func score(_ result: SheetMusicResult) -> Int {
        var value = 0
        switch result.access {
        case .download: value += 100
        case .linkOnly(.sourceIsLinkOnly): value += 60
        case .linkOnly(.commercialStore): value -= 100
        case .linkOnly(.notHTTPS): value -= 50
        case .linkOnly(.unknownSite), .linkOnly(.notADirectFile): break
        }
        let text = (result.title + " " + result.snippet).lowercased()
        value += publicDomainHints.filter { text.contains($0) }.count * 10
        value -= copyrightHints.filter { text.contains($0) }.count * 10
        return value
    }

    /// Highest score first; equal scores keep the search engine's order.
    static func ranked(_ results: [SheetMusicResult]) -> [SheetMusicResult] {
        results.enumerated()
            .sorted { lhs, rhs in
                let left = score(lhs.element)
                let right = score(rhs.element)
                return left != right ? left > right : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
