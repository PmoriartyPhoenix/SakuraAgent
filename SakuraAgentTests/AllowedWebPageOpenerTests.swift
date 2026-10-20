import Testing
import Foundation
@testable import SakuraAgent

struct AllowedWebPageOpenerTests {
    @Test func allowsTheExactAllowedHost() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(opener.isAllowed(URL(string: "https://wix.com/path")!))
    }

    @Test func allowsASubdomainOfTheAllowedHost() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(opener.isAllowed(URL(string: "https://support.wix.com/en/")!))
    }

    @Test func rejectsALookAlikeDomainWithTheAllowedHostAsAPrefix() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(!opener.isAllowed(URL(string: "https://wix.com.evil.example/")!))
    }

    @Test func rejectsALookAlikeDomainWithTheAllowedHostAsASuffixWithoutADot() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(!opener.isAllowed(URL(string: "https://evilwix.com/")!))
    }

    @Test func rejectsAnUnrelatedDomain() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(!opener.isAllowed(URL(string: "https://example.com/")!))
    }

    @Test func rejectsHTTPEvenForAnAllowedHost() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { _ in })
        #expect(!opener.isAllowed(URL(string: "http://wix.com/")!))
    }

    @Test func nilAllowlistAllowsAnyHTTPSHost() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: nil, openURL: { _ in })
        #expect(opener.isAllowed(URL(string: "https://support.apple.com/")!))
    }

    @Test func nilAllowlistStillRejectsHTTP() {
        let opener = AllowedWebPageOpener(allowedHostSuffixes: nil, openURL: { _ in })
        #expect(!opener.isAllowed(URL(string: "http://support.apple.com/")!))
    }

    @Test func openCallsTheInjectedHandlerOnlyWhenAllowed() {
        // Mutated sequentially within this single test body, never
        // actually accessed concurrently — see the identical note in
        // WebSearchCoordinatorTests.swift.
        nonisolated(unsafe) var openedURLs: [URL] = []
        let opener = AllowedWebPageOpener(allowedHostSuffixes: ["wix.com"], openURL: { openedURLs.append($0) })

        let openedAllowed = opener.open(URL(string: "https://wix.com/")!)
        let openedRejected = opener.open(URL(string: "https://evil.example/")!)

        #expect(openedAllowed)
        #expect(!openedRejected)
        #expect(openedURLs == [URL(string: "https://wix.com/")!])
    }
}
