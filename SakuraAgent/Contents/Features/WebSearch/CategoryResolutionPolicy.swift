import Foundation

/// Resolves what category (or categories) a single `search_web` call should
/// actually use, given three inputs: what the model asked for this time,
/// the user's "preferred" hint, and the user's hard block list.
///
/// Rules (plan: "the settings is a category hint, but also allow
/// categories to be explicitly blocked"):
/// - An explicit, non-blocked request from the model always wins outright.
/// - A blocked request is never honored — falls back to the hint instead
///   of dropping to no category at all, so a blocked ask still lands
///   somewhere sensible rather than silently going unfiltered.
/// - No request at all falls back to the hint.
/// - The block list is subtracted last either way, so a category hinted
///   and also blocked is never used.
nonisolated struct CategoryResolutionPolicy: Sendable {
    func resolve(requestedCategory: String?, hinted: Set<String>, blocked: Set<String>) -> Set<String> {
        let trimmedRequest = requestedCategory?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedRequest, !trimmedRequest.isEmpty, !blocked.contains(trimmedRequest) {
            return [trimmedRequest]
        }
        return hinted.subtracting(blocked)
    }
}
