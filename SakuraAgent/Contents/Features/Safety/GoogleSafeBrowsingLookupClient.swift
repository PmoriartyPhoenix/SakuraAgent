import Foundation
import GoogleAPIClientForREST_Safebrowsing

/// Calls Google Safe Browsing's v5 `urls.search` method through the
/// vendored `GoogleAPIClientForREST_Safebrowsing` client — kept in its
/// own file, separate from `SafeBrowsingChecker`'s tested logic, same
/// reason as every other real network client in this codebase. This is
/// the v5 API, not the classic v4 `threatMatches.find`: the only
/// `urls.search`-shaped method this vendored package generates. It takes
/// raw URL strings directly (no client-side hashing needed — that's only
/// required by the separate `hashes.search` endpoint).
///
/// `GTLRService`'s execution API is Objective-C completion-handler only
/// (no async/await variant exists in this package), so this wraps it in
/// `withCheckedContinuation` to present the same async interface every
/// other network client in this app uses.
nonisolated struct GoogleSafeBrowsingLookupClient: SafeBrowsingLookupClient {
    func search(urls: [String], apiKey: String) async -> SafeBrowsingLookupResult? {
        let service = GTLRSafebrowsingService()
        service.apiKey = apiKey
        let query = GTLRSafebrowsingQuery_UrlsSearch.query()
        query.urls = urls

        return await withCheckedContinuation { continuation in
            service.executeQuery(query) { _, response, error in
                guard
                    error == nil,
                    let response = response as? GTLRSafebrowsing_GoogleSecuritySafebrowsingV5SearchUrlsResponse
                else {
                    continuation.resume(returning: nil)
                    return
                }
                let threats = (response.threats ?? []).map {
                    SafeBrowsingThreatMatch(url: $0.url ?? "", threatTypes: $0.threatTypes ?? [])
                }
                continuation.resume(returning: SafeBrowsingLookupResult(threats: threats))
            }
        }
    }
}
