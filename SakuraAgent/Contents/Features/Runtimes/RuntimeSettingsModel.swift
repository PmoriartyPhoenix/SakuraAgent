import Foundation
import Observation

/// What the Runtimes settings show for one program.
nonisolated struct RuntimeStatusRow: Equatable, Sendable, Identifiable {
    enum Status: Equatable, Sendable {
        /// No source chosen yet and none found: the picker should be shown.
        case notChosen
        case ready
        /// The chosen copy is gone or cannot run. The app does not switch to another one by itself.
        case missing
    }

    let kind: RuntimeKind
    let source: RuntimeSource?
    let path: String?
    let version: String?
    let status: Status

    var id: RuntimeKind { kind }
}

/// What a person can do about a runtime, and the one place those choices are carried out.
/// A choice is only ever changed by one of these calls, never as a side effect of something else.
@MainActor
@Observable
final class RuntimeSettingsModel {
    private(set) var rows: [RuntimeStatusRow] = []
    /// Short text for the last action (progress or the reason it failed), per runtime.
    private(set) var messages: [RuntimeKind: String] = [:]
    private(set) var busyKinds: Set<RuntimeKind> = []
    private(set) var updateAvailable: [RuntimeKind: RuntimeVersion] = [:]

    private let choiceStore: RuntimeSourceChoiceStore
    private let locator: RuntimeLocator
    private let installer: OwnRuntimeInstaller
    private let resolver: any RuntimeReleaseResolving
    private let validator: RuntimeLocationValidator
    private let updateChecker: RuntimeUpdateChecker
    private let systemCandidates: [RuntimeKind: [String]]
    private let resetPythonEnvironments: @Sendable () -> Void

    init(
        choiceStore: RuntimeSourceChoiceStore = RuntimeSourceChoiceStore(),
        locator: RuntimeLocator = RuntimeLocator(),
        installer: OwnRuntimeInstaller = OwnRuntimeInstaller(),
        resolver: any RuntimeReleaseResolving = OfficialRuntimeReleaseResolver(),
        validator: RuntimeLocationValidator = RuntimeLocationValidator(),
        updateChecker: RuntimeUpdateChecker = RuntimeUpdateChecker(),
        systemCandidates: [RuntimeKind: [String]] = [
            .node: NodeCommandRunner.systemNodeCandidates,
            .python: SearxngCommandRunner.systemPython3Candidates,
        ],
        resetPythonEnvironments: @escaping @Sendable () -> Void = RuntimeSettingsModel.removeAppPythonEnvironments
    ) {
        self.choiceStore = choiceStore
        self.locator = locator
        self.installer = installer
        self.resolver = resolver
        self.validator = validator
        self.updateChecker = updateChecker
        self.systemCandidates = systemCandidates
        self.resetPythonEnvironments = resetPythonEnvironments
        refresh()
    }

    /// Deletes the SymPy and SearXNG virtual environments so the setup rebuilds them from the new interpreter.
    nonisolated static func removeAppPythonEnvironments() {
        try? FileManager.default.removeItem(at: PythonMathPaths().venvDirectory)
        try? FileManager.default.removeItem(at: SearxngPaths().venvDirectory)
    }

    func row(for kind: RuntimeKind) -> RuntimeStatusRow? { rows.first { $0.kind == kind } }

    /// Rereads every runtime. An install that already works is recorded as System without asking.
    func refresh() {
        for kind in RuntimeKind.allCases {
            locator.recordExistingInstallIfNeeded(kind, systemCandidates: candidates(kind))
        }
        rows = RuntimeKind.allCases.map(makeRow)
    }

    private func candidates(_ kind: RuntimeKind) -> [String] { systemCandidates[kind] ?? [] }

    private func makeRow(_ kind: RuntimeKind) -> RuntimeStatusRow {
        switch locator.lookup(kind, systemCandidates: candidates(kind)) {
        case .found(let url, let source):
            let version = source == .ownCopy ? installer.installedVersion(of: kind).map(\.description) : nil
            return RuntimeStatusRow(kind: kind, source: source, path: url.path, version: version, status: .ready)
        case .missingChosen(let source):
            return RuntimeStatusRow(kind: kind, source: source, path: nil, version: nil, status: .missing)
        case .notFound:
            return RuntimeStatusRow(kind: kind, source: nil, path: nil, version: nil, status: .notChosen)
        }
    }

    /// Changing Python rebuilds the SymPy and SearXNG environments, so the person is asked first.
    func needsConfirmation(changing kind: RuntimeKind, to source: RuntimeSource) -> Bool {
        guard kind == .python, let current = choiceStore.choice(for: kind) else { return false }
        return current != source
    }

    /// Uses the copy already on the Mac. Only allowed when one is there.
    func chooseSystem(_ kind: RuntimeKind) {
        guard candidates(kind).contains(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            messages[kind] = appString("No \(kind.displayName) was found on this Mac.")
            return
        }
        applyChoice(.system, for: kind)
    }

    /// Checks a program the person picked (it runs, and is new enough) and only then uses it.
    func chooseLocation(_ kind: RuntimeKind, executable: URL) async {
        busyKinds.insert(kind)
        defer { busyKinds.remove(kind) }
        let result = await validator.validate(executable, as: kind)
        guard case .valid = result else {
            messages[kind] = Self.describe(result, kind: kind)
            return
        }
        applyChoice(.chosenLocation(path: executable.path), for: kind)
    }

    /// Downloads and installs the app's own copy; it becomes the choice only once it is installed and checked.
    func installOwnCopy(_ kind: RuntimeKind) async {
        busyKinds.insert(kind)
        defer { busyKinds.remove(kind) }
        messages[kind] = appString("Downloading \(kind.displayName)…")
        do {
            let release = try await resolver.latestRelease(for: kind, line: nil)
            let wasChosen = choiceStore.choice(for: kind) == .ownCopy
            if !wasChosen, needsConfirmation(changing: kind, to: .ownCopy) { resetPythonEnvironments() }
            let version = try await installer.install(release)
            choiceStore.setChoice(.ownCopy, for: kind)
            messages[kind] = appString("\(kind.displayName) \(version.description) installed")
        } catch {
            messages[kind] = Self.describe(error, kind: kind)
        }
        refresh()
    }

    /// Installs a newer build of the installed line. Only the app's own copy is ever updated.
    func updateOwnCopy(_ kind: RuntimeKind) async {
        guard choiceStore.choice(for: kind) == .ownCopy else { return }
        busyKinds.insert(kind)
        defer { busyKinds.remove(kind) }
        do {
            if let release = await updateChecker.availableUpdate(for: kind) {
                try await installer.install(release)
                messages[kind] = appString("\(kind.displayName) updated to \(release.version.description)")
            } else {
                messages[kind] = appString("\(kind.displayName) is up to date")
            }
            updateAvailable[kind] = nil
        } catch {
            messages[kind] = Self.describe(error, kind: kind)
        }
        refresh()
    }

    /// Looks for a newer build, only when the app's own copy is the chosen source (otherwise no request is made).
    func checkForUpdate(_ kind: RuntimeKind) async {
        if let release = await updateChecker.availableUpdate(for: kind) {
            updateAvailable[kind] = release.version
        } else {
            updateAvailable[kind] = nil
        }
    }

    /// Deletes the app's own copy and forgets the choice, so the picker is offered again.
    func removeOwnCopy(_ kind: RuntimeKind) {
        guard choiceStore.choice(for: kind) == .ownCopy else { return }
        do {
            try installer.remove(kind)
            choiceStore.clearChoice(for: kind)
            updateAvailable[kind] = nil
            messages[kind] = nil
        } catch {
            messages[kind] = Self.describe(error, kind: kind)
        }
        refresh()
    }

    private func applyChoice(_ source: RuntimeSource, for kind: RuntimeKind) {
        if needsConfirmation(changing: kind, to: source) { resetPythonEnvironments() }
        choiceStore.setChoice(source, for: kind)
        messages[kind] = nil
        refresh()
    }

    nonisolated static func describe(_ result: RuntimeValidationResult, kind: RuntimeKind) -> String {
        switch result {
        case .valid: return ""
        case .notExecutable: return appString("That file can't be run.")
        case .versionUnreadable: return appString("That program didn't report a \(kind.displayName) version.")
        case .tooOld(let found, let needed): return appString("That is version \(found.description). \(kind.displayName) \(needed.description) or newer is needed.")
        }
    }

    nonisolated static func describe(_ error: Error, kind: RuntimeKind) -> String {
        guard let error = error as? RuntimeDownloadError else { return error.localizedDescription }
        switch error {
        case .noMatchingRelease, .feedUnreadable: return appString("Couldn't find a \(kind.displayName) download right now. Check the connection and try again.")
        case .checksumMissing, .checksumMismatch: return appString("The \(kind.displayName) download didn't match its published checksum, so it was discarded.")
        case .unsafeDownloadAddress, .unsafeArchive: return appString("The \(kind.displayName) download didn't look safe, so it was discarded.")
        case .notEnoughDiskSpace: return appString("Not enough free disk space to install \(kind.displayName).")
        case .programMissingFromArchive: return appString("The \(kind.displayName) download didn't contain the program.")
        case .notUsable(let result): return describe(result, kind: kind)
        }
    }
}
