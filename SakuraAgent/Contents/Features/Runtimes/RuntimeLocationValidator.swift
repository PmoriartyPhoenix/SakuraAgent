import Foundation

/// Why a program the person pointed to cannot be used.
nonisolated enum RuntimeValidationResult: Equatable, Sendable {
    case valid(RuntimeVersion)
    case notExecutable
    case versionUnreadable
    case tooOld(found: RuntimeVersion, needed: RuntimeVersion)
}

/// Checks a program by asking it for its version, the way a chosen location or an own copy is validated.
nonisolated struct RuntimeLocationValidator: Sendable {
    private let processRunner: any ProcessRunner

    init(processRunner: any ProcessRunner = FoundationProcessRunner()) {
        self.processRunner = processRunner
    }

    func validate(_ executable: URL, as kind: RuntimeKind) async -> RuntimeValidationResult {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return .notExecutable }
        var output = ""
        for await line in processRunner.run(executableURL: executable, arguments: ["--version"]) {
            output += line.text + "\n"
        }
        guard let version = RuntimeVersion.parse(output) else { return .versionUnreadable }
        let needed = kind.minimumVersion
        return version < needed ? .tooOld(found: version, needed: needed) : .valid(version)
    }
}
