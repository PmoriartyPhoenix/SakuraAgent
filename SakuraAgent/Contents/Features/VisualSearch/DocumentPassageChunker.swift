import Foundation
import NaturalLanguage

/// Splits a document's full text into overlapping, sentence-bounded
/// passages for `DocumentPassageRanker` to score individually — a file's
/// one Spotlight hit becomes several candidate snippets instead of just
/// "the text around the first literal match."
nonisolated enum DocumentPassageChunker {
    static func chunk(_ text: String, wordsPerPassage: Int = 120, wordOverlap: Int = 30) -> [String] {
        let sentences = sentences(in: text)
        guard !sentences.isEmpty else { return [] }

        var passages: [String] = []
        var current: [String] = []
        var currentWordCount = 0

        for (index, sentence) in sentences.enumerated() {
            current.append(sentence)
            currentWordCount += wordCount(in: sentence)
            let isLast = index == sentences.count - 1
            guard currentWordCount >= wordsPerPassage || isLast else { continue }

            passages.append(current.joined(separator: " "))
            guard !isLast else { break }

            var overlap: [String] = []
            var overlapWordCount = 0
            for sentence in current.reversed() {
                overlap.insert(sentence, at: 0)
                overlapWordCount += wordCount(in: sentence)
                if overlapWordCount >= wordOverlap { break }
            }
            current = overlap
            currentWordCount = overlapWordCount
        }
        return passages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func sentences(in text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            result.append(String(text[range]))
            return true
        }
        return result
    }

    private static func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }
}
