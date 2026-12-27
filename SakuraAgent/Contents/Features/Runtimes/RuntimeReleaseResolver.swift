import Foundation

/// Fetches a small text or JSON file. A protocol so release lookups are tested without a network.
nonisolated protocol RuntimeFeedFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

nonisolated struct URLSessionRuntimeFeedFetcher: RuntimeFeedFetching {
    func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json, text/plain", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RuntimeDownloadError.feedUnreadable }
        return data
    }
}

/// Finds the newest official build of a runtime.
nonisolated protocol RuntimeReleaseResolving: Sendable {
    /// `line` limits the search to one family: the Node major (22) or the Python 3 minor (12).
    /// `nil` means the newest Node LTS, or the app's default Python line.
    func latestRelease(for kind: RuntimeKind, line: Int?) async throws -> RuntimeRelease
}

/// Looks up nodejs.org and the python-build-standalone releases. Each result's address must pass `RuntimeDownloadPolicy`.
nonisolated struct OfficialRuntimeReleaseResolver: RuntimeReleaseResolving {
    /// The Python line the app installs when none is given.
    static let defaultPythonMinorLine = 12

    private let fetcher: any RuntimeFeedFetching
    private let architecture: RuntimeArchitecture

    static let nodeIndexURL = URL(string: "https://nodejs.org/dist/index.json")!
    static let pythonLatestReleaseURL = URL(string: "https://api.github.com/repos/astral-sh/python-build-standalone/releases/latest")!

    init(fetcher: any RuntimeFeedFetching = URLSessionRuntimeFeedFetcher(), architecture: RuntimeArchitecture = .current) {
        self.fetcher = fetcher
        self.architecture = architecture
    }

    func latestRelease(for kind: RuntimeKind, line: Int?) async throws -> RuntimeRelease {
        switch kind {
        case .node: return try await latestNode(major: line)
        case .python: return try await latestPython(minorLine: line ?? Self.defaultPythonMinorLine)
        }
    }

    private func latestNode(major: Int?) async throws -> RuntimeRelease {
        let index = try await fetcher.data(from: Self.nodeIndexURL)
        guard let version = NodeReleaseParser.latestVersion(indexJSON: index, major: major, architecture: architecture),
              let base = NodeReleaseParser.baseURL(for: version) else { throw RuntimeDownloadError.noMatchingRelease }
        let fileName = NodeReleaseParser.archiveName(for: version, architecture: architecture)
        let downloadURL = base.appendingPathComponent(fileName)
        let sumsURL = base.appendingPathComponent("SHASUMS256.txt")
        guard RuntimeDownloadPolicy.isAllowed(downloadURL, for: .node), RuntimeDownloadPolicy.isAllowed(sumsURL, for: .node) else {
            throw RuntimeDownloadError.unsafeDownloadAddress
        }
        let sums = String(decoding: try await fetcher.data(from: sumsURL), as: UTF8.self)
        guard let hash = ChecksumListParser.checksum(in: sums, fileName: fileName) else { throw RuntimeDownloadError.checksumMissing }
        return RuntimeRelease(kind: .node, version: version, downloadURL: downloadURL, sha256: hash)
    }

    private func latestPython(minorLine: Int) async throws -> RuntimeRelease {
        let releaseJSON = try await fetcher.data(from: Self.pythonLatestReleaseURL)
        guard let build = PythonReleaseParser.latestBuild(releaseJSON: releaseJSON, minorLine: minorLine, architecture: architecture),
              let sumsURL = PythonReleaseParser.checksumListURL(releaseJSON: releaseJSON) else { throw RuntimeDownloadError.noMatchingRelease }
        guard RuntimeDownloadPolicy.isAllowed(build.url, for: .python), RuntimeDownloadPolicy.isAllowed(sumsURL, for: .python) else {
            throw RuntimeDownloadError.unsafeDownloadAddress
        }
        let sums = String(decoding: try await fetcher.data(from: sumsURL), as: UTF8.self)
        guard let hash = ChecksumListParser.checksum(in: sums, fileName: build.fileName) else { throw RuntimeDownloadError.checksumMissing }
        return RuntimeRelease(kind: .python, version: build.version, downloadURL: build.url, sha256: hash)
    }
}
