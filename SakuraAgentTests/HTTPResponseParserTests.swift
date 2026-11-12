import Testing
import Foundation
@testable import SakuraAgent

struct HTTPResponseParserTests {
    @Test func parsesAPlainBodyAndStatusCode() throws {
        let raw = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{\"ok\":true}".utf8)

        let (data, statusCode) = try HTTPResponseParser.parse(raw)

        #expect(statusCode == 200)
        #expect(String(data: data, encoding: .utf8) == "{\"ok\":true}")
    }

    @Test func parsesANonSuccessStatusCode() throws {
        let raw = Data("HTTP/1.1 403 Forbidden\r\n\r\nnope".utf8)

        let (_, statusCode) = try HTTPResponseParser.parse(raw)

        #expect(statusCode == 403)
    }

    @Test func dechunksAChunkedBody() throws {
        // "4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n" decodes to "Wikipedia".
        let body = "4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n"
        let raw = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n\(body)".utf8)

        let (data, statusCode) = try HTTPResponseParser.parse(raw)

        #expect(statusCode == 200)
        #expect(String(data: data, encoding: .utf8) == "Wikipedia")
    }

    @Test func throwsOnAMissingHeaderBodySeparator() {
        let raw = Data("not a real http response".utf8)

        #expect(throws: SearxngTransportError.malformedResponse) {
            _ = try HTTPResponseParser.parse(raw)
        }
    }

    @Test func throwsOnAMalformedStatusLine() {
        let raw = Data("garbage\r\n\r\nbody".utf8)

        #expect(throws: SearxngTransportError.malformedResponse) {
            _ = try HTTPResponseParser.parse(raw)
        }
    }
}
