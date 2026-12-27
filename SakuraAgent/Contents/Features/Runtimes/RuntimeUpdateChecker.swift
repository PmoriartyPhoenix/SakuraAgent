import Foundation

/// Offers a newer build of a runtime, but only for one the person chose to have as the app's own copy and that is installed.
/// For every other source it makes no network request at all.
nonisolated struct RuntimeUpdateChecker: Sendable {
    private let choiceStore: RuntimeSourceChoiceStore
    private let installer: OwnRuntimeInstaller
    private let resolver: any RuntimeReleaseResolving

    init(
        choiceStore: RuntimeSourceChoiceStore = RuntimeSourceChoiceStore(),
        installer: OwnRuntimeInstaller = OwnRuntimeInstaller(),
        resolver: any RuntimeReleaseResolving = OfficialRuntimeReleaseResolver()
    ) {
        self.choiceStore = choiceStore
        self.installer = installer
        self.resolver = resolver
    }

    /// A newer release of the installed line (a newer Node major or Python minor is never offered), or `nil`.
    func availableUpdate(for kind: RuntimeKind) async -> RuntimeRelease? {
        guard choiceStore.choice(for: kind) == .ownCopy, let installed = installer.installedVersion(of: kind) else { return nil }
        let line = kind == .node ? installed.major : installed.minor
        guard let latest = try? await resolver.latestRelease(for: kind, line: line), latest.version > installed else { return nil }
        return latest
    }
}
