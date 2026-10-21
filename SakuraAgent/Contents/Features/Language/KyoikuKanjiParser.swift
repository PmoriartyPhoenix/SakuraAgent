import Foundation

/// Pulls kyōiku kanji (教育漢字) grade lists out of a reference page's HTML:
/// strips tags, then for each recognized grade heading collects every CJK
/// ideograph that follows it up to the next heading. Recognizes two heading
/// styles so it works against either of this feature's two sources (see
/// `KyoikuKanjiFetcher`): MEXT's own kanji-numeral headings (第一学年 ...
/// 第六学年) and kanji-link.com's "Grade N" headings. Pure and testable —
/// no network — separate from `KyoikuKanjiFetcher`, which owns the HTTP
/// call and decides which source's result (if either) is trustworthy
/// enough to cache.
nonisolated enum KyoikuKanjiParser {
    private static let kanjiNumerals: [Character: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
    /// MEXT's own page ends each grade's kanji list with this annotation
    /// (e.g. "（181字）") before moving on to unrelated page chrome —
    /// without truncating here, the last grade's segment runs past it all
    /// the way to the next marker (or, for the final grade, to the end of
    /// the document) and sweeps up footer/script text whose incidental CJK
    /// characters inflate the count. Sources without this annotation (the
    /// secondary source, test fixtures) are unaffected since the regex
    /// simply won't match.
    private static let countAnnotation = try? NSRegularExpression(pattern: #"（\d+字）"#)

    /// Grade number (1 through 6) -> that grade's own new kanji (not
    /// cumulative with earlier grades) found in `html`. A grade with no
    /// recognizable block is simply absent from the result rather than an
    /// empty string, so callers can tell "not found" from "found but empty".
    static func parseGradesFromHTML(_ html: String) -> [Int: String] {
        let text = stripTags(html)
        let markers = findGradeMarkers(in: text)
        guard !markers.isEmpty else { return [:] }

        let nsText = text as NSString
        var result: [Int: String] = [:]
        for (index, marker) in markers.enumerated() {
            let contentStart = marker.range.location + marker.range.length
            let contentEnd = index + 1 < markers.count ? markers[index + 1].range.location : nsText.length
            guard contentEnd > contentStart else { continue }

            let segment = truncatedAtCountAnnotation(
                nsText.substring(with: NSRange(location: contentStart, length: contentEnd - contentStart))
            )
            let kanjiOnly = segment.unicodeScalars.filter(isCJKIdeograph).map(Character.init)
            guard !kanjiOnly.isEmpty else { continue }
            // A later marker for the same grade (e.g. the heading repeated
            // in a table of contents before the real section) only replaces
            // an earlier, shorter find — keep whichever block is longer.
            if let existing = result[marker.grade], existing.count >= kanjiOnly.count { continue }
            result[marker.grade] = String(kanjiOnly)
        }
        return result
    }

    private struct GradeMarker {
        let grade: Int
        let range: NSRange
    }

    private static func findGradeMarkers(in text: String) -> [GradeMarker] {
        let nsText = text as NSString
        var markers: [GradeMarker] = []

        if let kanjiNumeralRegex = try? NSRegularExpression(pattern: #"第([一二三四五六])学年"#) {
            let matches = kanjiNumeralRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            for match in matches {
                guard match.numberOfRanges > 1, let numeralRange = Range(match.range(at: 1), in: text),
                      let numeral = text[numeralRange].first, let grade = kanjiNumerals[numeral] else { continue }
                markers.append(GradeMarker(grade: grade, range: match.range))
            }
        }

        if let gradeNumberRegex = try? NSRegularExpression(pattern: #"Grade\s+(\d+)"#, options: .caseInsensitive) {
            let matches = gradeNumberRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            for match in matches {
                guard match.numberOfRanges > 1, let gradeRange = Range(match.range(at: 1), in: text),
                      let grade = Int(text[gradeRange]), (1...6).contains(grade) else { continue }
                markers.append(GradeMarker(grade: grade, range: match.range))
            }
        }

        return markers.sorted { $0.range.location < $1.range.location }
    }

    private static func truncatedAtCountAnnotation(_ segment: String) -> String {
        guard let countAnnotation else { return segment }
        let nsSegment = segment as NSString
        guard let match = countAnnotation.firstMatch(in: segment, range: NSRange(location: 0, length: nsSegment.length)) else {
            return segment
        }
        return nsSegment.substring(to: match.range.location)
    }

    private static func isCJKIdeograph(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value)
    }

    private static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    }
}
