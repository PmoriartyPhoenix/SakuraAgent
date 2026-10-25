import Foundation

nonisolated enum GunzipExtractionError: Error, Equatable {
    case writeFailed
    case readFailed
}

/// Decompresses a `.gz` payload by shelling out to `/usr/bin/gunzip` — a
/// fixed system path, always present on macOS — through the same
/// `ProcessRunner` abstraction `AllowlistedCommandRunner` itself is built
/// on, rather than adding a zlib/Compression-framework dependency for
/// something the OS can already do.
///
/// Deliberately *not* routed through `AllowlistedCommandRunner`: that
/// type's safety property (no free-form arguments ever reach `Process`) is
/// about commands whose arguments could come from the model or user input
/// (`ollama pull <model>`); `gunzip`'s only argument here is a temp-file
/// path this struct creates itself, so the narrower `ProcessRunner` seam
/// already provides the same guarantee without pulling an unrelated
/// gunzip case into that enum.
nonisolated struct GunzipExtractor {
    private let processRunner: any ProcessRunner
    private let gunzipURL = URL(fileURLWithPath: "/usr/bin/gunzip")

    init(processRunner: any ProcessRunner = FoundationProcessRunner()) {
        self.processRunner = processRunner
    }

    func decompress(_ gzData: Data) async throws -> Data {
        let workingDirectory = FileManager.default.temporaryDirectory
        let inputURL = workingDirectory.appendingPathComponent("\(UUID().uuidString).gz")
        let outputURL = inputURL.deletingPathExtension()
        defer {
            try? FileManager.default.removeItem(at: inputURL)
            try? FileManager.default.removeItem(at: outputURL)
        }

        do {
            try gzData.write(to: inputURL)
        } catch {
            throw GunzipExtractionError.writeFailed
        }

        for await _ in processRunner.run(executableURL: gunzipURL, arguments: ["-k", "-f", inputURL.path]) {}

        guard let decompressed = try? Data(contentsOf: outputURL) else {
            throw GunzipExtractionError.readFailed
        }
        return decompressed
    }
}
