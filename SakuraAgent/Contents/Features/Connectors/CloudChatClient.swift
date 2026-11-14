import Foundation

/// One non-streaming request to a cloud model.
nonisolated struct CloudChatRequest: Sendable {
    let systemPrompt: String
    let userPrompt: String
    let modelName: String
    var images: [Data] = []
    var maximumOutputTokens = 1024
}

nonisolated enum CloudChatError: Error, Equatable {
    /// `statusCode` is the HTTP status (0 if there was none). The provider's
    /// own error text is kept so Settings can show it plainly; it never
    /// contains the API key, which only ever appears in a request header.
    case requestFailed(statusCode: Int, message: String)
    case unreadableResponse
}

nonisolated protocol CloudOneShotChatSending: Sendable {
    func send(_ request: CloudChatRequest) async throws -> String
}

nonisolated protocol CloudModelListing: Sendable {
    /// Model names the provider reports for this key; also the "Test
    /// connection" check (a bad key fails here).
    func availableModelNames() async throws -> [String]
}

nonisolated enum CloudImageMIMEType {
    /// Detects PNG / JPEG / GIF / WebP from magic bytes; defaults to PNG.
    static func detect(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if bytes.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        if bytes.count >= 12, bytes[0...3] == [0x52, 0x49, 0x46, 0x46], bytes[8...11] == [0x57, 0x45, 0x42, 0x50] { return "image/webp" }
        return "image/png"
    }
}

/// Pulls a readable message out of the common provider error shapes
/// (`{"error":{"message":...}}`, `{"error":"..."}`).
nonisolated enum CloudErrorMessage {
    static func extract(from data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data.prefix(300), encoding: .utf8) ?? ""
        }
        if let error = object["error"] as? [String: Any], let message = error["message"] as? String { return message }
        if let message = object["error"] as? String { return message }
        return String(data: data.prefix(300), encoding: .utf8) ?? ""
    }
}
