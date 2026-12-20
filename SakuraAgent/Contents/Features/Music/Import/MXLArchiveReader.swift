import Foundation

nonisolated enum MXLArchiveError: Error, Equatable {
    /// The archive could not be written to a temporary file, or a file could not be read back.
    case fileAccessFailed
    /// `META-INF/container.xml` is missing or names no usable score file.
    case missingRootFile
    /// The score file named by the container is not inside the archive or has an unsafe path.
    case unsafeOrMissingEntry
    /// The decompressed score is larger than the safety limit.
    case scoreTooLarge
}

/// Reads the MusicXML inside a compressed `.mxl` file (a ZIP archive whose
/// `META-INF/container.xml` names the score file).
///
/// Unzipping uses the system `/usr/bin/unzip` through `ProcessRunner`, the same
/// pattern as `GunzipExtractor`, instead of adding a ZIP package: its only
/// arguments are temp-file paths this type creates plus one archive entry
/// name that is checked first (relative, no `..`).
nonisolated struct MXLArchiveReader {
    /// Largest decompressed score accepted (a defense against zip bombs).
    static let maximumScoreBytes = 50 * 1024 * 1024

    private let processRunner: any ProcessRunner
    private let unzipURL = URL(fileURLWithPath: "/usr/bin/unzip")

    init(processRunner: any ProcessRunner = FoundationProcessRunner()) {
        self.processRunner = processRunner
    }

    /// Returns the MusicXML bytes held by an `.mxl` archive.
    func musicXMLData(fromArchive archiveData: Data) async throws -> Data {
        let workingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mxl-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: workingDirectory) }

        let archiveURL = workingDirectory.appendingPathComponent("score.mxl")
        do {
            try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
            try archiveData.write(to: archiveURL)
        } catch {
            throw MXLArchiveError.fileAccessFailed
        }
        let extractionDirectory = workingDirectory.appendingPathComponent("out", isDirectory: true)

        // 1. Read the container manifest to find which file is the score.
        try await extract(entry: "META-INF/container.xml", from: archiveURL, into: extractionDirectory)
        guard let containerData = try? Data(contentsOf: extractionDirectory.appendingPathComponent("META-INF/container.xml")),
              let rootFilePath = Self.rootFilePath(inContainerXML: containerData) else {
            throw MXLArchiveError.missingRootFile
        }
        guard Self.isSafeRelativePath(rootFilePath) else { throw MXLArchiveError.unsafeOrMissingEntry }

        // 2. Extract just that score file and read it back.
        try await extract(entry: rootFilePath, from: archiveURL, into: extractionDirectory)
        let scoreURL = extractionDirectory.appendingPathComponent(rootFilePath)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: scoreURL.path),
              let size = attributes[.size] as? Int else {
            throw MXLArchiveError.unsafeOrMissingEntry
        }
        guard size <= Self.maximumScoreBytes else { throw MXLArchiveError.scoreTooLarge }
        guard let scoreData = try? Data(contentsOf: scoreURL) else { throw MXLArchiveError.fileAccessFailed }
        return scoreData
    }

    /// `unzip -o -q <archive> <entry> -d <directory>`; the output lines are not needed.
    private func extract(entry: String, from archiveURL: URL, into directory: URL) async throws {
        for await _ in processRunner.run(
            executableURL: unzipURL,
            arguments: ["-o", "-q", archiveURL.path, entry, "-d", directory.path]
        ) {}
    }

    /// Finds the `full-path` of the first `<rootfile>` in a container manifest.
    static func rootFilePath(inContainerXML data: Data) -> String? {
        let parser = XMLParser(data: data)
        let delegate = ContainerManifestDelegate()
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return delegate.firstRootFilePath
    }

    /// A relative path with no `..` pieces, so it cannot point outside the extraction folder.
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/") else { return false }
        return !path.split(separator: "/").contains("..")
    }
}

/// Collects the first `<rootfile full-path="…">` of a MusicXML container manifest.
private nonisolated final class ContainerManifestDelegate: NSObject, XMLParserDelegate {
    private(set) var firstRootFilePath: String?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "rootfile", firstRootFilePath == nil {
            firstRootFilePath = attributeDict["full-path"]
        }
    }
}
