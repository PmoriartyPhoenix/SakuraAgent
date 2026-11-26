import Foundation
import MapKit

/// Answers questions a plain dictionary can settle — a Japanese word, a
/// reading, a single kanji, "X in Japanese" — without asking any model.
/// Returns `nil` when the question isn't a dictionary lookup, or when the
/// dictionary has nothing, so the panel carries on as usual.
nonisolated struct DeterministicLookupAgent: Sendable {
    /// Exact kanji/reading match first, then English gloss (see `DictionaryLookupStore`).
    let lookup: @Sendable (String) -> [DictionaryEntry]

    private static let maximumLookupCharacters = 20
    private static let maximumEntries = 6

    init(lookup: @escaping @Sendable (String) -> [DictionaryEntry] = { DictionaryLookupStore().lookupEitherDirection($0) }) {
        self.lookup = lookup
    }

    func note(for question: String) -> EnsembleAgentNote? {
        let subject = Self.lookupSubject(in: question)
        guard !subject.isEmpty else { return nil }

        var entries = lookup(subject)
        // A short run of kanji that isn't a word on its own: look up each character.
        if entries.isEmpty, Self.containsKanji(subject), subject.count <= 6 {
            entries = subject.filter(Self.isKanji).flatMap { lookup(String($0)) }
        }
        guard !entries.isEmpty else { return nil }

        let lines = entries.prefix(Self.maximumEntries).map { entry -> String in
            var line = "\(entry.displayForm)"
            if !entry.kanji.isEmpty, !entry.reading.isEmpty { line += " (\(entry.reading))" }
            line += ": \(entry.glosses.prefix(5).joined(separator: "; "))"
            if let grade = entry.grade { line += " [kyōiku grade \(grade)]" }
            return line
        }
        return EnsembleAgentNote(kind: .dictionary, title: "Dictionary", text: lines.joined(separator: "\n"), detail: "Looked up directly in the offline JMdict / KANJIDIC dictionaries; no language model was used.")
    }

    /// The word being asked about, or empty when this doesn't look like a
    /// dictionary question. Japanese text must be present, or the question
    /// must explicitly ask for a Japanese translation or a kanji.
    static func lookupSubject(in question: String) -> String {
        var text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = text.lowercased()

        // "how do you say freedom in japanese", "kanji for freedom", "freedom in japanese"
        let englishPatterns = [
            #"^(?:how do (?:you|i) say|what(?:'s| is) the japanese (?:word )?for|japanese (?:word )?for|kanji for|translate)\s+(.+?)(?:\s+in japanese)?\??$"#,
            #"^(.+?)\s+in (?:japanese|kanji)\??$"#,
        ]
        for pattern in englishPatterns {
            if let range = lowercased.range(of: pattern, options: .regularExpression),
               let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: lowercased, range: NSRange(range, in: lowercased)),
               match.numberOfRanges > 1, let captured = Range(match.range(at: 1), in: lowercased) {
                return String(lowercased[captured]).trimmingCharacters(in: .whitespaces)
            }
        }

        guard text.contains(where: { isKanji($0) || isKana($0) }) else { return "" }
        // Strip common question furniture around the word.
        for noise in ["の意味", "って何", "とは", "の読み方", "を調べて", "?", "？", "。", "「", "」"] {
            text = text.replacingOccurrences(of: noise, with: "")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maximumLookupCharacters, !text.contains(" ") else { return "" }
        return text
    }

    static func containsKanji(_ text: String) -> Bool { text.contains(where: isKanji) }

    static func isKanji(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    private static func isKana(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
    }
}

/// One place found by the maps agent.
nonisolated struct MapPlace: Identifiable, Equatable, Sendable {
    let id = UUID()
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double

    /// One line for the agent's note, e.g. "Blue Bottle — 1 Main St (37.7749, -122.4194)".
    var summaryLine: String {
        "\(name) — \(address) (\(String(format: "%.4f, %.4f", latitude, longitude)))"
    }
}

/// Looks up places for the panel's maps agent.
nonisolated protocol MapSearching: Sendable {
    func search(query: String) async -> [MapPlace]
}

/// Apple Maps search through MapKit (network when needed).
nonisolated struct MapKitSearcher: MapSearching {
    private static let maximumResults = 5

    func search(query: String) async -> [MapPlace] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.prefix(Self.maximumResults).compactMap { item -> MapPlace? in
            guard let name = item.name else { return nil }
            let coordinate = item.location.coordinate
            return MapPlace(name: name, address: item.address?.fullAddress ?? "", latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
    }
}

/// Decides whether a question is about places, so the maps agent only joins
/// the panel when it has something to say.
nonisolated enum MapsIntentDetector {
    private static let keywords = [
        "near me", "nearby", "near ", "directions to", "how do i get to", "how to get to", "where is", "where's",
        "address of", "map of", "on the map", "restaurant", "cafe", "coffee shop", "closest", "nearest",
        "地図", "近く", "最寄り", "どこにある", "行き方", "住所", "レストラン", "カフェ",
    ]

    static func isLocationQuestion(_ question: String) -> Bool {
        let lowercased = question.lowercased()
        return keywords.contains { lowercased.contains($0) }
    }
}

/// Decides whether a message is small talk or a status check ("how are
/// you?", "hello"), which the main model can answer by itself — the panel
/// would only add delay, and a web search for it is pointless.
nonisolated enum ConversationalIntentDetector {
    /// Written in `normalized` form (lowercase, no punctuation), so "how's it going?" is "hows it going".
    private static let phrases: Set<String> = [
        "hi", "hello", "hey", "hi there", "hello there", "hey there", "good morning", "good afternoon",
        "good evening", "thanks", "thank you", "ok", "okay", "whats up",
        "こんにちは", "おはよう", "おはようございます", "こんばんは", "ありがとう", "ありがとうございます",
    ]

    /// Questions about how the assistant itself is doing — answered with its actual status.
    private static let statusPhrases: Set<String> = [
        "how are you", "how are you doing", "how are you today", "how are you feeling", "how do you feel",
        "how are you feeling today", "how do you feel today", "hows it going", "how do you do",
        "how have you been", "are you there", "are you ok", "are you okay", "are you working",
        "are you ready", "are you online", "you there", "status", "your status", "system status",
        "whats your status",
        "元気ですか", "お元気ですか", "調子はどう", "調子はどうですか", "気分はどう", "気分はどうですか", "状態は",
    ]

    /// `extraPhrases` are the user's own small-talk keywords, already passed through `normalized`.
    static func isConversational(_ question: String, extraPhrases: Set<String> = []) -> Bool {
        let normalized = normalized(question)
        return phrases.contains(normalized) || extraPhrases.contains(normalized)
    }

    /// "How are you?", "how do you feel", "status". `extraPhrases` are the user's own status keywords.
    static func isStatusRequest(_ question: String, extraPhrases: Set<String> = []) -> Bool {
        let normalized = normalized(question)
        return statusPhrases.contains(normalized) || extraPhrases.contains(normalized)
    }

    /// Lowercased, with punctuation and extra spacing dropped, so "How are you?!" matches "how are you".
    static func normalized(_ text: String) -> String {
        text.lowercased()
            .unicodeScalars
            .filter { !CharacterSet.punctuationCharacters.contains($0) && !CharacterSet.symbols.contains($0) }
            .reduce(into: "") { $0.unicodeScalars.append($1) }
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
