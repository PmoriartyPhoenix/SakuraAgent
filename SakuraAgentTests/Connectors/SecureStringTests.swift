import Foundation
import Testing
@testable import SakuraAgent

struct SecureStringTests {
    @Test func revealRoundTripsTheSecret() {
        let secret = SecureString("sk-test-123")
        #expect(secret.withRevealedString { $0 } == "sk-test-123")
        #expect(secret.byteCount == 11)
    }

    @Test func storedBytesAreNotThePlainSecret() throws {
        let plain = Array("sk-test-123".utf8)
        let secret = SecureString(copying: plain.withUnsafeBufferPointer { $0 })
        // Reflection exposes no stored value, and the printed forms are redacted.
        #expect(Mirror(reflecting: secret).children.isEmpty)
        #expect(!"\(secret)".contains("sk-test"))
        #expect(!String(reflecting: secret).contains("sk-test"))
        var dumped = ""
        dump(secret, to: &dumped)
        #expect(!dumped.contains("sk-test"))
    }

    @Test func emptyAndWhitespaceSecretsAreHandled() {
        #expect(SecureString("").isEmpty)
        #expect(SecureString("").withRevealedString { $0 } == "")
        #expect(SecureString("  \n").trimmedNonEmptyCopy() == nil)
        #expect(SecureString("").trimmedNonEmptyCopy() == nil)
        #expect(SecureString("  key\n").trimmedNonEmptyCopy()?.withRevealedString { $0 } == "key")
    }

    @Test func wipingInitZeroesTheSourceData() {
        var data = Data("abc".utf8)
        let secret = SecureString(wiping: &data)
        #expect(data.allSatisfy { $0 == 0 })
        #expect(secret.withRevealedString { $0 } == "abc")
    }

    @Test func matchesComparesContentAndLength() {
        #expect(SecureString("abc").matches(SecureString("abc")))
        #expect(!SecureString("abc").matches(SecureString("abd")))
        #expect(!SecureString("abc").matches(SecureString("abcd")))
    }

    @Test func revealedBufferIsHandedToTheClosure() {
        let sum = SecureString("AB").withRevealedBytes { $0.reduce(0) { $0 + Int($1) } }
        #expect(sum == 65 + 66)
    }
}
