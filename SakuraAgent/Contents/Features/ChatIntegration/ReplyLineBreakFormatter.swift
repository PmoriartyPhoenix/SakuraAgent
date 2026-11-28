import Foundation

/// Display-only: makes a reply's line structure survive Markdown rendering.
/// Markdown folds a single line break inside a paragraph into a space, so a model
/// that writes a list or headings as plain lines gets them run together
/// ("Gandalf MoviesThe Lord of the Rings…"). Each single line break becomes a hard
/// break and a lone "⸻" line becomes a real horizontal rule; blank lines, fenced code
/// and the stored message are left alone.
nonisolated enum ReplyLineBreakFormatter {
    static func format(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var output: [String] = []
        var isInsideCodeFence = false
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { isInsideCodeFence.toggle() }
            // The long dash some models use as a divider.
            let isDivider = !isInsideCodeFence && trimmed.allSatisfy { $0 == "⸻" } && !trimmed.isEmpty
            if isDivider {
                if let previous = output.last, !previous.isEmpty { output.append("") }
                output.append("---")
                // A blank line after the rule keeps the next line from reading as a heading underline.
                if index + 1 < lines.count, !lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty { output.append("") }
                continue
            }
            let nextLine = index + 1 < lines.count ? lines[index + 1] : nil
            let nextIsDivider = nextLine.map { next in
                let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                return !nextTrimmed.isEmpty && nextTrimmed.allSatisfy { $0 == "⸻" }
            } ?? false
            let continuesParagraph = !isInsideCodeFence && !trimmed.isEmpty && !trimmed.hasPrefix("```")
                && (nextLine.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false) && !nextIsDivider
            output.append(continuesParagraph && !line.hasSuffix("  ") ? line + "  " : line)
        }
        return output.joined(separator: "\n")
    }
}
