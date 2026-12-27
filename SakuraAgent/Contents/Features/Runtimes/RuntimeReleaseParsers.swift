import Foundation

/// Reads a `SHASUMS256.txt` / `SHA256SUMS` list (`<hash>  <file name>` per line).
nonisolated enum ChecksumListParser {
    static func checksum(in list: String, fileName: String) -> String? {
        for line in list.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let name = parts[1].hasPrefix("*") ? String(parts[1].dropFirst()) : String(parts[1])
            if name == fileName {
                let hash = String(parts[0]).lowercased()
                return hash.count == 64 && hash.allSatisfy(\.isHexDigit) ? hash : nil
            }
        }
        return nil
    }
}

/// Reads nodejs.org's release feed (`/dist/index.json`, newest first).
nonisolated enum NodeReleaseParser {
    private struct Entry: Decodable {
        let version: String
        let lts: LTS
        let files: [String]

        /// The feed has `false` for non-LTS releases and the code name (a string) for LTS ones.
        enum LTS: Decodable {
            case no, yes
            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let flag = try? container.decode(Bool.self) { self = flag ? .yes : .no } else { self = .yes }
            }
        }
    }

    /// The newest stable release: the newest LTS when `major` is `nil`, otherwise the newest of that major.
    /// Releases without a build for `architecture` and pre-releases are skipped.
    static func latestVersion(indexJSON: Data, major: Int?, architecture: RuntimeArchitecture) -> RuntimeVersion? {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: indexJSON) else { return nil }
        let fileKey = "osx-\(architecture.nodeName)-tar"
        var best: RuntimeVersion?
        for entry in entries where !entry.version.contains("-") && entry.files.contains(fileKey) {
            guard let version = RuntimeVersion.parse(entry.version) else { continue }
            if let major { guard version.major == major else { continue } } else { guard entry.lts == .yes else { continue } }
            if best == nil || version > best! { best = version }
        }
        return best
    }

    static func archiveName(for version: RuntimeVersion, architecture: RuntimeArchitecture) -> String {
        "node-v\(version)-darwin-\(architecture.nodeName).tar.gz"
    }

    static func baseURL(for version: RuntimeVersion) -> URL? {
        URL(string: "https://nodejs.org/dist/v\(version)/")
    }
}

/// Reads python-build-standalone's GitHub release JSON.
nonisolated enum PythonReleaseParser {
    private struct ReleaseInfo: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let assets: [Asset]
    }

    /// The address of the release's checksum list.
    static func checksumListURL(releaseJSON: Data) -> URL? {
        guard let info = try? JSONDecoder().decode(ReleaseInfo.self, from: releaseJSON),
              let asset = info.assets.first(where: { $0.name == "SHA256SUMS" }) else { return nil }
        return URL(string: asset.browser_download_url)
    }

    /// The newest `install_only` build of Python 3.`minorLine` for this processor (not the free-threaded or stripped builds).
    static func latestBuild(releaseJSON: Data, minorLine: Int, architecture: RuntimeArchitecture) -> (version: RuntimeVersion, fileName: String, url: URL)? {
        guard let info = try? JSONDecoder().decode(ReleaseInfo.self, from: releaseJSON) else { return nil }
        let prefix = "cpython-3.\(minorLine)."
        let suffix = "-\(architecture.pythonName)-apple-darwin-install_only.tar.gz"
        var best: (RuntimeVersion, String, URL)?
        for asset in info.assets where asset.name.hasPrefix(prefix) && asset.name.hasSuffix(suffix) {
            // cpython-3.12.16+20261215-aarch64-apple-darwin-install_only.tar.gz
            let versionText = asset.name.dropFirst("cpython-".count).prefix(while: { $0 != "+" })
            guard let version = RuntimeVersion.parse(String(versionText)), version.minor == minorLine,
                  let url = URL(string: asset.browser_download_url) else { continue }
            if best == nil || version > best!.0 { best = (version, asset.name, url) }
        }
        return best.map { (version: $0.0, fileName: $0.1, url: $0.2) }
    }
}
