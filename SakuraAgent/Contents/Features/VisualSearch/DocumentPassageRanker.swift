import Foundation
import ManifoldKit
import NaturalLanguage

/// One passage of a document plus its embedding, as stored by
/// `DocumentPassageCache`. An empty `embedding` means no embedder was
/// available for this passage's language — `DocumentPassageRanker` falls
/// back to lexical-only scoring for it.
nonisolated struct DocumentPassage: Equatable, Sendable {
    let text: String
    let embedding: [Float]
}

nonisolated enum DocumentPassageEmbedder {
    static func embed(chunks: [String], backend: (any EmbeddingBackend)?) async -> [DocumentPassage] {
        guard let backend, !chunks.isEmpty else {
            return chunks.map { DocumentPassage(text: $0, embedding: []) }
        }
        guard let vectors = try? await backend.embed(chunks), vectors.count == chunks.count else {
            return chunks.map { DocumentPassage(text: $0, embedding: []) }
        }
        return zip(chunks, vectors).map { DocumentPassage(text: $0, embedding: $1) }
    }
}

/// Ranks Spotlight's candidate files by semantic closeness to the query,
/// not just literal word overlap — the in-memory "middle ground" between
/// plain Spotlight and a full RAG index (see the plan's discussion of
/// why). Reads/chunks/embeds off the main actor; only `DocumentPassageCache`
/// itself is touched on the main actor, and only briefly.
nonisolated struct DocumentPassageRanker {
    struct RankedHit: Sendable {
        let hit: DocumentHit
        let bestPassages: [String]
        let relevance: Double
    }

    private let maxCandidates: Int
    private let maxConcurrentFiles: Int
    private let timeBudget: TimeInterval
    private let inlineCapCharacters: Int
    private let maxOutputResults: Int
    /// Overridable for tests (a fake `EmbeddingBackend` with fixed vectors);
    /// defaults to the real `NLEmbeddingBackend` selection.
    private let embeddingBackendProvider: @Sendable (SupportedLanguage) -> (any EmbeddingBackend)?

    init(
        maxCandidates: Int = 15,
        maxConcurrentFiles: Int = 4,
        timeBudget: TimeInterval = 3,
        inlineCapCharacters: Int = 200_000,
        maxOutputResults: Int = 8,
        embeddingBackendProvider: @escaping @Sendable (SupportedLanguage) -> (any EmbeddingBackend)? = DocumentPassageRanker.embeddingBackend(for:)
    ) {
        self.maxCandidates = maxCandidates
        self.maxConcurrentFiles = maxConcurrentFiles
        self.timeBudget = timeBudget
        self.embeddingBackendProvider = embeddingBackendProvider
        self.inlineCapCharacters = inlineCapCharacters
        self.maxOutputResults = maxOutputResults
    }

    func rank(query: String, candidates: [DocumentHit], language: SupportedLanguage, cache: DocumentPassageCache) async -> [RankedHit] {
        let limited = Array(candidates.prefix(maxCandidates))
        guard !limited.isEmpty else { return [] }

        let backend = embeddingBackendProvider(language)
        let queryVector = await Self.embed(query, backend: backend)
        let deadline = Date().addingTimeInterval(timeBudget)

        var results: [Int: RankedHit] = [:]
        await withTaskGroup(of: (Int, RankedHit?).self) { group in
            var nextIndex = 0
            var active = 0

            func launch(_ index: Int) {
                let hit = limited[index]
                group.addTask {
                    guard Date() < deadline else { return (index, nil) }
                    let ranked = await Self.scoreCandidate(
                        hit, query: query, queryVector: queryVector, backend: backend,
                        cache: cache, language: language, inlineCapCharacters: inlineCapCharacters
                    )
                    return (index, ranked)
                }
                active += 1
            }

            while nextIndex < limited.count, active < maxConcurrentFiles {
                launch(nextIndex)
                nextIndex += 1
            }
            while let (index, ranked) = await group.next() {
                active -= 1
                if let ranked { results[index] = ranked }
                if nextIndex < limited.count, Date() < deadline {
                    launch(nextIndex)
                    nextIndex += 1
                }
            }
        }

        return limited.indices
            .compactMap { results[$0] }
            .sorted { $0.relevance > $1.relevance }
            .prefix(maxOutputResults)
            .map { $0 }
    }

    private static func scoreCandidate(
        _ hit: DocumentHit,
        query: String,
        queryVector: [Float]?,
        backend: (any EmbeddingBackend)?,
        cache: DocumentPassageCache,
        language: SupportedLanguage,
        inlineCapCharacters: Int
    ) async -> RankedHit? {
        let cached = await MainActor.run { cache.cachedPassages(for: hit.fileURL, language: language) }
        let passages: [DocumentPassage]
        if let cached {
            passages = cached.passages
        } else {
            guard let text = DocumentSnippetExtractor.extractText(from: hit.fileURL, maxCharacters: inlineCapCharacters) else {
                return RankedHit(hit: hit, bestPassages: [hit.snippet], relevance: hit.relevance)
            }
            let isComplete = text.utf8.count < inlineCapCharacters
            let chunks = DocumentPassageChunker.chunk(text)
            let embedded = await DocumentPassageEmbedder.embed(chunks: chunks, backend: backend)
            await MainActor.run {
                cache.store(passages: embedded, isComplete: isComplete, for: hit.fileURL, language: language, embeddingBackend: backend)
            }
            passages = embedded
        }
        guard !passages.isEmpty else {
            return RankedHit(hit: hit, bestPassages: [hit.snippet], relevance: hit.relevance)
        }

        let scoredPassages = passages.map { passage -> (text: String, score: Double) in
            let lexicalScore = lexicalOverlap(query: query, text: passage.text)
            guard let queryVector, !passage.embedding.isEmpty else {
                return (passage.text, lexicalScore)
            }
            let semanticScore = cosineSimilarity(queryVector, passage.embedding)
            return (passage.text, 0.7 * semanticScore + 0.3 * lexicalScore)
        }
        let best = scoredPassages.sorted { $0.score > $1.score }.prefix(2)
        guard let topScore = best.first?.score else {
            return RankedHit(hit: hit, bestPassages: [hit.snippet], relevance: hit.relevance)
        }
        return RankedHit(hit: hit, bestPassages: best.map(\.text), relevance: min(max(topScore, 0), 1))
    }

    private static func embeddingBackend(for language: SupportedLanguage) -> (any EmbeddingBackend)? {
        switch language {
        case .english: return NLEmbeddingBackend(language: .english)
        case .japanese: return NLEmbeddingBackend(language: .japanese)
        }
    }

    private static func embed(_ text: String, backend: (any EmbeddingBackend)?) async -> [Float]? {
        guard let backend else { return nil }
        guard let vectors = try? await backend.embed([text]), let vector = vectors.first, !vector.isEmpty else { return nil }
        return vector
    }

    /// Maps d3-style cosine similarity (−1…1) to 0…1 so it sits on the same
    /// scale as the lexical score and the relevance gauge.
    private static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0, normA: Float = 0, normB: Float = 0
        for index in a.indices {
            dot += a[index] * b[index]
            normA += a[index] * a[index]
            normB += b[index] * b[index]
        }
        guard normA > 0, normB > 0 else { return 0 }
        let similarity = Double(dot) / (Double(normA).squareRoot() * Double(normB).squareRoot())
        return min(max((similarity + 1) / 2, 0), 1)
    }

    private static func lexicalOverlap(query: String, text: String) -> Double {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        }
        let queryWords = words(query)
        guard !queryWords.isEmpty else { return 0 }
        let textWords = words(text)
        return Double(queryWords.intersection(textWords).count) / Double(queryWords.count)
    }
}
