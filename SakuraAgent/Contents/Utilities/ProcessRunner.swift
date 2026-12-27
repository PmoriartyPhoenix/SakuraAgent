import Foundation

/// A single line of output from a running command, tagged by stream.
///
/// `nonisolated` because this project defaults unannotated types to the main
/// actor (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`); this type crosses
/// actor boundaries freely (produced by a background `actor` ProcessRunner,
/// consumed anywhere), so it must not be pinned to the main actor.
nonisolated struct ProcessOutputLine: Sendable, Equatable {
    enum Stream: Sendable {
        case standardOutput
        case standardError
    }

    let stream: Stream
    let text: String
    /// Overall progress (0...1) of the operation this line belongs to, when
    /// the source can report it (model downloads do); `nil` for plain output.
    var fraction: Double? = nil
}

/// Runs a fixed executable with arguments, without a shell, streaming output
/// line by line and supporting cooperative cancellation.
///
/// Abstracted behind a protocol so `AllowlistedCommandRunner` and its callers
/// are testable with a fake that never touches the real system.
///
/// `nonisolated` so that `actor` conformers (`FoundationProcessRunner` and
/// test fakes) aren't forced to match this project's main-actor-by-default
/// setting — actors have their own isolation and can't also be main-actor.
///
/// Note: exit-status checking is not yet implemented — a command that
/// launches successfully but exits non-zero currently looks the same as one
/// that succeeded, since nothing reads the process's termination status.
/// Tracked as a Phase 1 follow-up in the plan; `StartupCoordinator` only
/// currently distinguishes "cancelled" (via `Task` cancellation) from
/// "completed".
nonisolated protocol ProcessRunner: Sendable {
    /// Runs `executableURL` with `arguments`, yielding each output line as it
    /// arrives. The stream finishes after the process exits or is cancelled.
    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine>

    /// Same as `run(executableURL:arguments:)` but with an explicit
    /// environment for the process (`nil` means "inherit this app's").
    func run(executableURL: URL, arguments: [String], environment: [String: String]?) -> AsyncStream<ProcessOutputLine>
}

extension ProcessRunner {
    /// Runners that don't support a custom environment ignore it.
    func run(executableURL: URL, arguments: [String], environment: [String: String]?) -> AsyncStream<ProcessOutputLine> {
        run(executableURL: executableURL, arguments: arguments)
    }
}

/// Runs commands with Foundation's `Process`/`Pipe`. Chosen over Apple's
/// `swift-subprocess` package because that package could not be resolved in
/// this project (see `Docs/Decisions/Package-Choices.md`); `Process`/`Pipe`
/// already satisfy every Phase 1 requirement (no shell, streamed output,
/// polite-then-forced cancellation). No mutable state, so a plain
/// `nonisolated` struct — no actor needed.
nonisolated struct FoundationProcessRunner: ProcessRunner {
    /// How long to wait after a polite terminate before sending SIGKILL.
    private let forceKillDelay: Duration

    init(forceKillDelay: Duration = .seconds(3)) {
        self.forceKillDelay = forceKillDelay
    }

    func run(executableURL: URL, arguments: [String]) -> AsyncStream<ProcessOutputLine> {
        run(executableURL: executableURL, arguments: arguments, environment: nil)
    }

    func run(executableURL: URL, arguments: [String], environment: [String: String]?) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { continuation in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            // Never pass Xcode preview's injected library on to a child program (see `ChildProcessEnvironment`).
            process.environment = ChildProcessEnvironment.scrubbed(environment ?? ProcessInfo.processInfo.environment)

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let forceKillDelay = forceKillDelay
            continuation.onTermination = { @Sendable _ in
                guard process.isRunning else { return }
                process.terminate()
                Task {
                    try? await Task.sleep(for: forceKillDelay)
                    if process.isRunning {
                        kill(process.processIdentifier, SIGKILL)
                    }
                }
            }

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                    continuation.yield(ProcessOutputLine(stream: .standardOutput, text: String(line)))
                }
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                    continuation.yield(ProcessOutputLine(stream: .standardError, text: String(line)))
                }
            }

            process.terminationHandler = { _ in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                // A quick command can exit before the handlers above have read its output, so
                // read whatever is still in the pipes before ending the stream.
                for (pipe, stream) in [(stdoutPipe, ProcessOutputLine.Stream.standardOutput), (stderrPipe, .standardError)] {
                    let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
                    guard let text = String(data: remaining, encoding: .utf8) else { continue }
                    for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                        continuation.yield(ProcessOutputLine(stream: stream, text: String(line)))
                    }
                }
                continuation.finish()
            }

            do {
                try process.run()
            } catch {
                continuation.yield(ProcessOutputLine(stream: .standardError, text: "Failed to launch: \(error.localizedDescription)"))
                continuation.finish()
            }
        }
    }
}
