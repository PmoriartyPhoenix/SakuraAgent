import Foundation

nonisolated enum ScoreRecognitionError: Error, Equatable {
    case readerNotInstalled
    case timedOut
    /// The reader ran but wrote no score (a blurry or unsupported page, or the reader failed); `detail` is the end of its output.
    case noScoreProduced(detail: String)
    case unsupportedInput(String)
}

/// Turns a picture or PDF of sheet music into a score. More engines can be added behind this.
nonisolated protocol ScoreRecognitionEngine: Sendable {
    func recognize(input: URL, workFolder: URL) async throws -> MusicScore
}

/// Runs Audiveris as a separate program (`-batch -export`), reads the MusicXML it writes and hands it to the normal importer.
/// Audiveris is never loaded into the app: files go in and files come out.
nonisolated struct AudiverisBridge: ScoreRecognitionEngine {
    static let supportedInputExtensions = ["png", "jpg", "jpeg", "tif", "tiff", "bmp", "gif", "pdf"]
    /// A scan of a few pages should finish well inside this.
    static let defaultTimeoutSeconds: Double = 600

    private let paths: MusicReaderPaths
    private let processRunner: any ProcessRunner
    private let timeoutSeconds: Double
    private let importer: ScoreImporter

    init(
        paths: MusicReaderPaths = MusicReaderPaths(),
        processRunner: any ProcessRunner = FoundationProcessRunner(),
        timeoutSeconds: Double = AudiverisBridge.defaultTimeoutSeconds,
        importer: ScoreImporter = ScoreImporter()
    ) {
        self.paths = paths
        self.processRunner = processRunner
        self.timeoutSeconds = timeoutSeconds
        self.importer = importer
    }

    /// The arguments for one run: no window, MusicXML out, into `outputFolder`.
    static func arguments(input: URL, outputFolder: URL) -> [String] {
        ["-batch", "-export", "-output", outputFolder.path, "--", input.path]
    }

    func recognize(input: URL, workFolder: URL) async throws -> MusicScore {
        guard Self.supportedInputExtensions.contains(input.pathExtension.lowercased()) else {
            throw ScoreRecognitionError.unsupportedInput(input.pathExtension)
        }
        guard FileManager.default.isExecutableFile(atPath: paths.executable.path) else { throw ScoreRecognitionError.readerNotInstalled }
        let outputFolder = workFolder.appendingPathComponent("reader-output", isDirectory: true)
        try? FileManager.default.removeItem(at: outputFolder)
        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)

        let tail = try await runWithTimeout(input: input, outputFolder: outputFolder)
        guard let scoreFile = Self.findScoreFile(in: outputFolder) else {
            throw ScoreRecognitionError.noScoreProduced(detail: tail)
        }
        return try await importer.importScore(from: scoreFile)
    }

    /// Runs the reader and returns the last few lines of its output. The reader is stopped when the time is up.
    private func runWithTimeout(input: URL, outputFolder: URL) async throws -> String {
        let executable = paths.executable
        let runner = processRunner
        let arguments = Self.arguments(input: input, outputFolder: outputFolder)
        let limit = timeoutSeconds
        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                var lastLines: [String] = []
                for await line in runner.run(executableURL: executable, arguments: arguments) {
                    lastLines.append(line.text)
                    if lastLines.count > 8 { lastLines.removeFirst() }
                }
                return lastLines.joined(separator: "\n")
            }
            group.addTask {
                try await Task.sleep(for: .seconds(limit))
                return nil
            }
            // The first task to finish decides; the other is cancelled (which also stops the reader).
            let first = try await group.next() ?? nil
            group.cancelAll()
            guard let output = first else { throw ScoreRecognitionError.timedOut }
            return output
        }
    }

    /// The exported score: compressed MusicXML first, then plain, searched through the reader's output folders.
    static func findScoreFile(in folder: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        var candidates: [URL] = []
        for case let url as URL in enumerator where ["mxl", "musicxml", "xml"].contains(url.pathExtension.lowercased()) {
            candidates.append(url)
        }
        return candidates.sorted { lhs, rhs in
            let order = ["mxl": 0, "musicxml": 1, "xml": 2]
            let left = order[lhs.pathExtension.lowercased()] ?? 3, right = order[rhs.pathExtension.lowercased()] ?? 3
            return left == right ? lhs.path < rhs.path : left < right
        }.first
    }
}
