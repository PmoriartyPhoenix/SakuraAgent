import Foundation
import Security

/// Holds a secret (an API key) so it never sits in memory as a plain,
/// contiguous string that a heap dump or memory scan could read.
///
/// Protection layers:
/// - The secret is stored XOR-masked against a random pad of the same
///   length, in two separate buffers, so neither buffer alone contains it.
/// - Both buffers are `mlock`ed (best effort) so they are not paged to swap.
/// - Both buffers are overwritten with `memset_s` (which the compiler may
///   not optimise away) before being freed in `deinit`.
/// - The plain bytes exist only inside `withRevealedBytes`, in a temporary
///   buffer that is zeroed as soon as the closure returns.
/// - `description`, `debugDescription` and `Mirror` never show the value,
///   so logging or `dump` can't leak it.
///
/// Limits (honest ones): `withRevealedString` and anything that turns the
/// secret into a Swift `String`/`Data` (a URLRequest header, for instance)
/// makes a copy this type can't zero. Keep those scopes as short as
/// possible, and prefer `withRevealedBytes`.
nonisolated final class SecureString: @unchecked Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let byteCount: Int
    private let maskedBytes: UnsafeMutablePointer<UInt8>
    private let padBytes: UnsafeMutablePointer<UInt8>

    var isEmpty: Bool { byteCount == 0 }

    /// Copies the bytes into protected storage. The caller still owns the
    /// buffer it passed in and should wipe it.
    init(copying source: UnsafeBufferPointer<UInt8>) {
        (maskedBytes, padBytes) = Self.makeProtectedStorage(from: source)
        byteCount = source.count
    }

    /// Convenience for the one place a `String` is unavoidable (a SecureField
    /// entry). The temporary copy of the string is the caller's to drop.
    init(_ string: String) {
        var mutableCopy = string
        // The storage is built inside the closure: the buffer pointer is
        // only valid there and must not escape.
        let storage = mutableCopy.withUTF8 { (Self.makeProtectedStorage(from: UnsafeBufferPointer(start: $0.baseAddress, count: $0.count)), $0.count) }
        (maskedBytes, padBytes) = storage.0
        byteCount = storage.1
    }

    /// Takes ownership of `data`'s contents and wipes the original.
    init(wiping data: inout Data) {
        let storage = data.withUnsafeBytes { raw in
            (Self.makeProtectedStorage(from: raw.bindMemory(to: UInt8.self)), raw.count)
        }
        (maskedBytes, padBytes) = storage.0
        byteCount = storage.1
        data.resetBytes(in: 0..<data.count)
    }

    /// Allocates the two locked buffers and fills them: a random pad, and
    /// the plain bytes XOR the pad. The plain bytes are never stored.
    private static func makeProtectedStorage(from source: UnsafeBufferPointer<UInt8>) -> (masked: UnsafeMutablePointer<UInt8>, pad: UnsafeMutablePointer<UInt8>) {
        // Allocate at least one byte so the pointers are always valid.
        let allocationSize = max(source.count, 1)
        let masked = UnsafeMutablePointer<UInt8>.allocate(capacity: allocationSize)
        let pad = UnsafeMutablePointer<UInt8>.allocate(capacity: allocationSize)
        masked.initialize(repeating: 0, count: allocationSize)
        pad.initialize(repeating: 0, count: allocationSize)
        mlock(masked, allocationSize)
        mlock(pad, allocationSize)
        if source.count > 0 {
            _ = SecRandomCopyBytes(kSecRandomDefault, source.count, pad)
            for index in 0..<source.count {
                masked[index] = source[index] ^ pad[index]
            }
        }
        return (masked, pad)
    }

    deinit {
        let allocationSize = max(byteCount, 1)
        memset_s(maskedBytes, allocationSize, 0, allocationSize)
        memset_s(padBytes, allocationSize, 0, allocationSize)
        munlock(maskedBytes, allocationSize)
        munlock(padBytes, allocationSize)
        maskedBytes.deallocate()
        padBytes.deallocate()
    }

    /// Gives `body` the plain bytes, then zeroes the temporary buffer.
    func withRevealedBytes<Result>(_ body: (UnsafeBufferPointer<UInt8>) throws -> Result) rethrows -> Result {
        let allocationSize = max(byteCount, 1)
        let revealed = UnsafeMutablePointer<UInt8>.allocate(capacity: allocationSize)
        revealed.initialize(repeating: 0, count: allocationSize)
        mlock(revealed, allocationSize)
        defer {
            memset_s(revealed, allocationSize, 0, allocationSize)
            munlock(revealed, allocationSize)
            revealed.deallocate()
        }
        for index in 0..<byteCount {
            revealed[index] = maskedBytes[index] ^ padBytes[index]
        }
        return try body(UnsafeBufferPointer(start: revealed, count: byteCount))
    }

    /// Reveals the secret as a `String` for APIs that only accept one (HTTP
    /// header values). The `String` copy cannot be zeroed — keep `body`
    /// short and don't let the string escape it.
    func withRevealedString<Result>(_ body: (String) throws -> Result) rethrows -> Result {
        try withRevealedBytes { bytes in
            try body(String(decoding: bytes, as: UTF8.self))
        }
    }

    /// Whitespace-trimmed copy; used on pasted keys that picked up a newline.
    /// Returns `nil` when nothing is left.
    func trimmedNonEmptyCopy() -> SecureString? {
        withRevealedBytes { bytes in
            let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
            guard
                let first = bytes.firstIndex(where: { !whitespace.contains($0) }),
                let last = bytes.lastIndex(where: { !whitespace.contains($0) })
            else { return nil }
            return SecureString(copying: UnsafeBufferPointer(rebasing: bytes[first...last]))
        }
    }

    /// Compares without early exit so timing doesn't reveal where two
    /// secrets differ.
    func matches(_ other: SecureString) -> Bool {
        guard byteCount == other.byteCount else { return false }
        return withRevealedBytes { mine in
            other.withRevealedBytes { theirs in
                var difference: UInt8 = 0
                for index in 0..<mine.count { difference |= mine[index] ^ theirs[index] }
                return difference == 0
            }
        }
    }

    var description: String { "SecureString(redacted, \(byteCount) bytes)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}
