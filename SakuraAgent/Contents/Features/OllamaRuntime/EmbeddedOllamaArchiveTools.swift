import CryptoKit
import Foundation

/// The archive operations the installer needs besides downloading. A protocol
/// so the installer is tested with a fake instead of real files and processes.
nonisolated protocol EmbeddedOllamaArchiveTooling: Sendable {
    /// Lowercase hex SHA-256 of the file.
    func sha256(of file: URL) throws -> String
    /// Unpacks a `.tgz` into `directory`.
    func extract(archive: URL, into directory: URL) async throws
    /// Throws unless macOS accepts the program's code signature as intact.
    func verifyCodeSignature(of program: URL) async throws
}

nonisolated enum EmbeddedOllamaArchiveToolError: Error, Equatable {
    case toolFailed(tool: String, status: Int32)
}

/// Real implementation: streaming SHA-256, and the system `tar` and
/// `codesign` programs (fixed paths, fixed arguments, no shell).
nonisolated struct SystemEmbeddedOllamaArchiveTools: EmbeddedOllamaArchiveTooling {
    func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        // Read in 4 MB pieces so a ~200 MB archive never sits in memory whole.
        while let chunk = try handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func extract(archive: URL, into directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await run("/usr/bin/tar", arguments: ["-xzf", archive.path, "-C", directory.path])
    }

    func verifyCodeSignature(of program: URL) async throws {
        try await run("/usr/bin/codesign", arguments: ["--verify", "--strict", program.path])
    }

    /// Runs one fixed tool and throws if it exits non-zero.
    private func run(_ toolPath: String, arguments: [String]) async throws {
        let status: Int32 = await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: toolPath)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in continuation.resume(returning: finished.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
        guard status == 0 else { throw EmbeddedOllamaArchiveToolError.toolFailed(tool: (toolPath as NSString).lastPathComponent, status: status) }
    }
}
