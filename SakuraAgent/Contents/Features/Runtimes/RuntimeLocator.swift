import Foundation

/// Where the app keeps the runtimes it downloaded itself, under Application Support (never in Homebrew or the system).
nonisolated struct RuntimeOwnCopyPaths: Sendable {
    let root: URL

    init(root: URL = RuntimeOwnCopyPaths.defaultRoot) {
        self.root = root
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/Runtimes", isDirectory: true)
    }

    func directory(for kind: RuntimeKind) -> URL {
        root.appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    /// The program inside the app's own copy (`<folder>/bin/node` or `<folder>/bin/python3`).
    func executableURL(for kind: RuntimeKind) -> URL {
        directory(for: kind).appendingPathComponent("bin/\(kind.executableName)")
    }
}

/// What the locator found for one runtime.
nonisolated enum RuntimeLookupResult: Equatable, Sendable {
    /// The program to run, and the source it came from (`nil` when nothing was chosen and the usual places were searched).
    case found(URL, source: RuntimeSource?)
    /// The chosen source's copy is gone or cannot run. The app does not try another copy; the person repairs, switches or locates.
    case missingChosen(RuntimeSource)
    /// Nothing was chosen and the usual places have none.
    case notFound
}

/// The one place that decides which Node or Python to run. It reads the saved choice and
/// **never falls back to another copy** when the chosen one is missing.
nonisolated struct RuntimeLocator: Sendable {
    private let choiceStore: RuntimeSourceChoiceStore
    private let ownCopyPaths: RuntimeOwnCopyPaths
    private let isExecutable: @Sendable (String) -> Bool

    init(
        choiceStore: RuntimeSourceChoiceStore = RuntimeSourceChoiceStore(),
        ownCopyPaths: RuntimeOwnCopyPaths = RuntimeOwnCopyPaths(),
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) {
        self.choiceStore = choiceStore
        self.ownCopyPaths = ownCopyPaths
        self.isExecutable = isExecutable
    }

    /// `systemCandidates` are the full paths to try, in order, for the system/Homebrew copy; each caller keeps its own order.
    func lookup(_ kind: RuntimeKind, systemCandidates: [String]) -> RuntimeLookupResult {
        let source = choiceStore.choice(for: kind)
        switch source {
        case .ownCopy:
            let url = ownCopyPaths.executableURL(for: kind)
            return isExecutable(url.path) ? .found(url, source: .ownCopy) : .missingChosen(.ownCopy)
        case .chosenLocation(let path):
            return isExecutable(path) ? .found(URL(fileURLWithPath: path), source: source) : .missingChosen(source ?? .system)
        case .system, nil:
            if let path = systemCandidates.first(where: isExecutable) {
                return .found(URL(fileURLWithPath: path), source: source)
            }
            return source == nil ? .notFound : .missingChosen(.system)
        }
    }

    /// The program to run, or `nil` when it is missing (for callers that only need to know whether it can run).
    func locate(_ kind: RuntimeKind, systemCandidates: [String]) -> URL? {
        if case .found(let url, _) = lookup(kind, systemCandidates: systemCandidates) { return url }
        return nil
    }

    /// An install that already works is recorded as the System choice without asking, so existing setups are left alone.
    /// Does nothing when a choice is already saved or no system copy is found.
    @discardableResult
    func recordExistingInstallIfNeeded(_ kind: RuntimeKind, systemCandidates: [String]) -> Bool {
        guard choiceStore.choice(for: kind) == nil, systemCandidates.contains(where: isExecutable) else { return false }
        choiceStore.setChoice(.system, for: kind)
        return true
    }
}
