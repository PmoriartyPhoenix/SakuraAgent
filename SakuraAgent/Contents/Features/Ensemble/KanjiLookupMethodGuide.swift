import Foundation

/// The standard ways to find a kanji in a dictionary, for the "how do I look
/// this up?" follow-up. Deterministic: the dictionary import keeps no radical
/// or stroke data, so the guide teaches the method rather than asserting a
/// character's radical or stroke count (which a model might get wrong).
nonisolated enum KanjiLookupMethodGuide {
    static let methods = """
    Standard ways to look up a kanji in a dictionary:
    1. By radical (部首索引): find the part that classifies the character (e.g. 氵 water, 亻 person, 艹 grass — often on the left or top). Find that radical in the radical index, ordered by the radical's stroke count, then scan its section for the character by its remaining stroke count.
    2. By total stroke count (総画索引): count every stroke, then scan the characters with that count. Use this when the radical is unclear.
    3. By reading (音訓索引): if you know the on'yomi or kun'yomi, search that reading in the reading index.
    4. By SKIP code: classify the shape as 1 left-right, 2 top-bottom, 3 enclosure, or 4 other, then count the strokes in each part.
    5. On a screen: draw the character with handwriting input, or pick its components in a radical-search tool.
    To count strokes, follow standard stroke order and write each stroke without lifting the pen.
    """

    /// - Parameter facts: dictionary lines for the character (meaning, reading, grade); empty
    ///   in homework mode, where the aim is to teach the method, not hand over the answer.
    static func note(characters: [Character], facts: [String]) -> EnsembleAgentNote {
        var lines = ["Kanji asked about: \(String(characters))"]
        lines.append(contentsOf: facts)
        lines.append(methods)
        lines.append("Teach these steps for this character; ask the user to try the radical and stroke count themselves.")
        return EnsembleAgentNote(
            kind: .dictionary,
            title: "Kanji lookup method",
            text: lines.joined(separator: "\n"),
            detail: "Standard dictionary lookup methods; no language model was used."
        )
    }
}
