import Foundation

nonisolated enum HomebrewServiceLauncherError: Error, Equatable {
    case homebrewNotInstalled
}

/// Starts, installs, and upgrades Ollama via Homebrew, on top of
/// `AllowlistedCommandRunner`. Exists as its own type (rather than callers
/// reaching for `AllowlistedCommand` directly) so the "Homebrew not found"
/// check lives in one place and the startup flow reads in domain terms
/// ("start the service") instead of command-line terms.
nonisolated struct HomebrewServiceLauncher {
    private let commandRunner: AllowlistedCommandRunner
    private let isHomebrewInstalled: @Sendable () -> Bool

    init(
        commandRunner: AllowlistedCommandRunner,
        isHomebrewInstalled: @escaping @Sendable () -> Bool = HomebrewServiceLauncher.defaultIsHomebrewInstalled
    ) {
        self.commandRunner = commandRunner
        self.isHomebrewInstalled = isHomebrewInstalled
    }

    func startOllamaService() throws -> AsyncStream<ProcessOutputLine> {
        guard isHomebrewInstalled() else { throw HomebrewServiceLauncherError.homebrewNotInstalled }
        return try commandRunner.run(.startOllamaService)
    }

    func installOllama() throws -> AsyncStream<ProcessOutputLine> {
        guard isHomebrewInstalled() else { throw HomebrewServiceLauncherError.homebrewNotInstalled }
        return try commandRunner.run(.installOllama)
    }

    func upgradeOllama() throws -> AsyncStream<ProcessOutputLine> {
        guard isHomebrewInstalled() else { throw HomebrewServiceLauncherError.homebrewNotInstalled }
        return try commandRunner.run(.upgradeOllama)
    }

    static func defaultIsHomebrewInstalled() -> Bool {
        AllowlistedCommandRunner.defaultLocateExecutable("brew") != nil
    }
}
