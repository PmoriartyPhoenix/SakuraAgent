import Foundation

/// Every on-disk location and the network address of the app's own private
/// Ollama. The program itself lives under the signed-in user's Application
/// Support folder, so each macOS user account gets an independent copy and
/// nothing depends on files another account (or Homebrew) owns. Downloaded
/// models are the exception: they live in one shared folder so every user on
/// the Mac uses the same copies instead of downloading gigabytes again.
nonisolated struct EmbeddedOllamaPaths: Sendable {
    let root: URL
    /// The user whose private port is used (injectable for tests).
    let userID: UInt32
    /// The port picked at launch by `EmbeddedOllamaPortSelector`, when one was
    /// saved; otherwise the port derived from the user ID.
    let chosenPort: Int?
    /// The one folder all users' servers read and write models in.
    let sharedModelsDirectory: URL
    /// The folder a standalone Ollama used before this app managed one;
    /// its models are cloned into the shared folder once.
    let legacyUserModelsDirectory: URL

    init(
        root: URL = EmbeddedOllamaPaths.defaultRoot,
        userID: UInt32 = getuid(),
        chosenPort: Int? = EmbeddedOllamaPortStore.persistedPort(),
        sharedModelsDirectory: URL = EmbeddedOllamaPaths.defaultSharedModelsDirectory,
        legacyUserModelsDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models", isDirectory: true)
    ) {
        self.root = root
        self.userID = userID
        self.chosenPort = chosenPort
        self.sharedModelsDirectory = sharedModelsDirectory
        self.legacyUserModelsDirectory = legacyUserModelsDirectory
    }

    /// `/Users/Shared` is the standard place macOS offers for files every
    /// account can reach.
    static var defaultSharedModelsDirectory: URL {
        URL(fileURLWithPath: "/Users/Shared/SakuraAgent/Ollama/Models", isDirectory: true)
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/Ollama", isDirectory: true)
    }

    /// Loopback ports are shared by every user on the Mac, so a fixed port
    /// (Ollama's usual 11434) would let one account's server answer for
    /// another's. Each user starts from their own port derived from their user
    /// ID; if something else already owns it, the launch-time selector moves to
    /// a free one and saves it (`chosenPort`).
    var port: Int { chosenPort ?? Self.basePort(forUserID: userID) }

    /// The starting port for a user, before any conflict is resolved.
    static func basePort(forUserID userID: UInt32) -> Int {
        EmbeddedOllamaPortStore.portRange.lowerBound + Int(userID % UInt32(EmbeddedOllamaPortStore.portRange.count))
    }
    var hostAddress: String { "127.0.0.1:\(port)" }
    var serverURL: URL { URL(string: "http://\(hostAddress)")! }

    /// One folder per installed release, so an update can be unpacked and
    /// checked beside the working copy before it replaces it.
    var versionsDirectory: URL { root.appendingPathComponent("versions", isDirectory: true) }
    func versionDirectory(_ version: String) -> URL { versionsDirectory.appendingPathComponent(version, isDirectory: true) }
    func binaryURL(version: String) -> URL { versionDirectory(version).appendingPathComponent("ollama") }

    /// Records which version is the active one (switched only after a new
    /// release has been fully verified).
    var currentVersionFile: URL { root.appendingPathComponent("current-version.txt") }

    var installedVersion: String? {
        guard let text = try? String(contentsOf: currentVersionFile, encoding: .utf8) else { return nil }
        let version = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !version.isEmpty, FileManager.default.isExecutableFile(atPath: binaryURL(version: version).path) else { return nil }
        return version
    }

    var installedBinaryURL: URL? { installedVersion.map(binaryURL(version:)) }

    /// Where `OLLAMA_MODELS` points normally: the folder shared by every user.
    var modelsDirectory: URL { sharedModelsDirectory }

    /// This user's own models folder, used instead when the shared folder can't
    /// be written to (for example it was created by another account without
    /// group write access).
    var privateModelsDirectory: URL { root.appendingPathComponent("Models", isDirectory: true) }
}
