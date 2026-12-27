import Foundation

/// The programs SakuraAgent can run that come from outside the app.
nonisolated enum RuntimeKind: String, CaseIterable, Sendable, Codable {
    case node
    case python

    /// The name shown to people.
    var displayName: String {
        switch self {
        case .node: "Node.js"
        case .python: "Python"
        }
    }

    /// The oldest version the app's tools work with.
    var minimumVersion: RuntimeVersion {
        switch self {
        case .node: RuntimeVersion(major: NodeCommandRunner.minimumMajorVersion, minor: 0, patch: 0)
        case .python: RuntimeVersion(major: 3, minor: 10, patch: 0)
        }
    }

    /// The program's file name inside a `bin` folder.
    var executableName: String {
        switch self {
        case .node: "node"
        case .python: "python3"
        }
    }
}

extension RuntimeKind: Identifiable {
    nonisolated var id: String { rawValue }
}

/// Where a runtime comes from. It is chosen once and kept; the app never switches it on its own.
nonisolated enum RuntimeSource: Equatable, Sendable, Codable {
    /// The copy already on the Mac (the system one or one installed with Homebrew).
    case system
    /// A copy the app downloaded into its own folder, used only by the app.
    case ownCopy
    /// An install the user pointed to (the program's full path); used as is and never updated.
    case chosenLocation(path: String)
}

/// A program version, such as 22.4.1 or 3.12.
nonisolated struct RuntimeVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: RuntimeVersion, rhs: RuntimeVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    /// Reads the first version found in a line such as `v22.4.1`, `Python 3.12.4` or `Python 3.13`.
    static func parse(_ text: String) -> RuntimeVersion? {
        for word in text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            let trimmed = word.hasPrefix("v") ? word.dropFirst() : word[...]
            let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2, parts.count <= 4 else { continue }
            let numbers = parts.prefix(3).map { Int($0) }
            guard numbers.allSatisfy({ $0 != nil }) else { continue }
            let values = numbers.compactMap { $0 }
            return RuntimeVersion(major: values[0], minor: values[1], patch: values.count > 2 ? values[2] : 0)
        }
        return nil
    }
}
