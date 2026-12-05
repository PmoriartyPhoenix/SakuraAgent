import SwiftUI
import AppKit
import MarkdownUI

/// A small "Copy" button that puts text on the clipboard and briefly says so. The text is built
/// when the button is pressed, so a long reply is not rebuilt on every redraw.
struct CopyTextButton: View {
    let title: String
    let help: String
    let text: () -> String
    @State private var didCopy = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(), forType: .string)
            didCopy = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                didCopy = false
            }
        } label: {
            Label(didCopy ? appString("Copied") : title, systemImage: didCopy ? "checkmark" : "doc.on.doc")
                .font(.caption)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// A fenced code block in a reply, with a Copy button. The assistant puts anything the user is
/// meant to paste elsewhere (a prompt for the Wix AI tools, page text, code) in one of these.
private struct CopyableCodeBlock: View {
    let configuration: CodeBlockConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let language = configuration.language, !language.isEmpty {
                    Text(language.uppercased())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                CopyTextButton(
                    title: appString("Copy"),
                    help: appString("Copy this text so you can paste it somewhere else"),
                    text: { configuration.content }
                )
            }
            // Wraps instead of scrolling sideways: a prompt is a paragraph, not a line of code.
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
                .markdownTextStyle {
                    FontFamilyVariant(.monospaced)
                    FontSize(.em(0.94))
                }
                .textSelection(.enabled)
        }
        .padding(10)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .markdownMargin(top: .zero, bottom: .em(1))
    }
}

extension Theme {
    /// The chat's Markdown look: the basic theme, with a Copy button on every code block.
    static let sakuraChat = Theme.basic.codeBlock { configuration in
        CopyableCodeBlock(configuration: configuration)
    }
}

/// What "Copy response" puts on the clipboard.
nonisolated enum AssistantReplyCopy {
    /// The reply as it reads on screen: no Markdown symbols (`**`, `#`, backticks), list bullets
    /// and numbers kept, code block text as written, and links as "text (address)" so a copied
    /// login link is not lost. (MarkdownUI's own plain-text export drops link addresses.)
    static func displayedText(fromMarkdown markdown: String) -> String {
        var isInsideFence = false
        var lines: [String] = []
        for line in markdown.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                isInsideFence.toggle()
                continue
            }
            lines.append(isInsideFence ? line : plainLine(line))
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func plainLine(_ line: String) -> String {
        var text = line
        text = text.replacing(#/^\s{0,3}#{1,6}\s+/#, with: "")            // headings
        text = text.replacing(#/^\s{0,3}>\s?/#, with: "")                  // block quotes
        text = text.replacing(#/^(\s*)[*+]\s+/#) { "\($0.1)- " }           // "* item" bullets
        text = text.replacing(#/!\[([^\]]*)\]\(([^)\s]+)[^)]*\)/#) { $0.1.isEmpty ? String($0.2) : String($0.1) }
        text = text.replacing(#/\[([^\]]+)\]\(([^)\s]+)[^)]*\)/#) { $0.1 == $0.2 ? String($0.2) : "\($0.1) (\($0.2))" }
        text = text.replacing(#/\*\*(.+?)\*\*/#) { String($0.1) }          // bold
        text = text.replacing(#/__(.+?)__/#) { String($0.1) }
        text = text.replacing(#/~~(.+?)~~/#) { String($0.1) }              // strikethrough
        // Italics. ICU patterns, because Swift's regex literals have no lookbehind.
        text = text.replacingOccurrences(of: #"(?<![*\w])\*(?!\s)(.+?)(?<!\s)\*(?![*\w])"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?<!\w)_(?!\s)(.+?)(?<!\s)_(?!\w)"#, with: "$1", options: .regularExpression)
        text = text.replacing(#/`([^`]+)`/#) { String($0.1) }              // inline code
        return text
    }
}
