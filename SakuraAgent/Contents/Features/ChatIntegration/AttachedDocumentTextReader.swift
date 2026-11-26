import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Turns a user-picked file into plain text for the chat draft. Covers plain
/// text, Markdown, source code / math markup (LaTeX, JSON, CSV, notebooks…),
/// PDF, rich documents (RTF/RTFD/DOC/DOCX/ODT/HTML) and Apple Pages.
nonisolated struct AttachedDocumentTextReader: Sendable {
    private let maxCharacters: Int

    init(maxCharacters: Int = 200_000) {
        self.maxCharacters = maxCharacters
    }

    /// Extensions with no (or an unreliable) system UTType that are still
    /// plain text — code, math and data formats the file picker must accept.
    static let additionalTextExtensions: [String] = [
        "md", "markdown", "mdown", "txt", "text", "log", "rst", "adoc",
        "tex", "latex", "bib", "sty", "typ", "ipynb", "csv", "tsv", "json", "jsonl",
        "yaml", "yml", "toml", "xml", "ini", "cfg", "plist",
        "swift", "py", "js", "ts", "tsx", "jsx", "java", "kt", "c", "h", "cpp", "hpp", "cc",
        "m", "mm", "cs", "go", "rs", "rb", "php", "sh", "zsh", "sql", "r", "jl", "lua", "pl",
        "scala", "hs", "ml", "lean", "nb", "wl", "sage", "mac", "mw", "mpl", "gp", "css", "scss"
    ]

    /// Document formats read through PDFKit / `NSAttributedString` / unzip.
    static let additionalDocumentExtensions: [String] = [
        "pdf", "rtf", "rtfd", "doc", "docx", "odt", "html", "htm", "webarchive", "pages"
    ]

    /// Every type the attach picker should offer: images plus all of the above.
    static var pickerContentTypes: [UTType] {
        var types: [UTType] = [.image, .text, .plainText, .sourceCode, .pdf, .rtf, .rtfd, .html, .json, .xml, .delimitedText, .yaml]
        for fileExtension in additionalTextExtensions + additionalDocumentExtensions {
            if let type = UTType(filenameExtension: fileExtension), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    /// Text of the document at `url`, or `nil` when no reader understands it.
    /// The caller must already hold security-scoped access to `url`.
    func readText(from url: URL) -> String? {
        let fileExtension = url.pathExtension.lowercased()
        if fileExtension == "pages" {
            return readPages(at: url)
        }
        let type = UTType(filenameExtension: fileExtension)
        if type?.conforms(to: .pdf) == true {
            return readPDF(at: url)
        }
        let isPlainTextLike = type?.conforms(to: .text) == true && type?.conforms(to: .rtf) != true
            && type?.conforms(to: .html) != true
        if Self.additionalTextExtensions.contains(fileExtension) || isPlainTextLike,
           let text = readPlainText(at: url) {
            return text
        }
        if let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) {
            return limited(attributed.string)
        }
        // Unknown extension: last resort is treating it as text.
        return readPlainText(at: url)
    }

    private func limited(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(text.prefix(maxCharacters))
    }

    private func readPDF(at url: URL) -> String? {
        guard let text = PDFDocument(url: url)?.string else { return nil }
        return limited(text)
    }

    /// Lets Foundation sniff the encoding (UTF-8/16, BOM) and falls back to
    /// Shift-JIS / Latin-1 so legacy files still decode.
    private func readPlainText(at url: URL) -> String? {
        var detectedEncoding = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &detectedEncoding) {
            return limited(text)
        }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        for encoding in [String.Encoding.shiftJIS, .isoLatin1] {
            if let text = String(data: data, encoding: encoding) { return limited(text) }
        }
        return nil
    }

    /// A Pages file is a zip (or a package folder) whose `QuickLook/Preview.pdf`
    /// holds a rendering of the document; its text layer is what we read.
    /// Newer Pages versions that omit the PDF fall back to the preview-less
    /// `NSAttributedString` path (which returns nothing), so the caller shows
    /// the "couldn't read" message.
    private func readPages(at url: URL) -> String? {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            return readPDF(at: url.appendingPathComponent("QuickLook/Preview.pdf"))
        }
        let temporaryPreview = FileManager.default.temporaryDirectory
            .appendingPathComponent("pages-preview-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: temporaryPreview) }
        guard extractZipEntry("QuickLook/Preview.pdf", from: url, to: temporaryPreview) else { return nil }
        return readPDF(at: temporaryPreview)
    }

    private func extractZipEntry(_ entryPath: String, from archive: URL, to destination: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", archive.path, entryPath]
        guard FileManager.default.createFile(atPath: destination.path, contents: nil),
              let outputHandle = try? FileHandle(forWritingTo: destination)
        else { return false }
        defer { try? outputHandle.close() }
        process.standardOutput = outputHandle
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return false
        }
        return process.terminationStatus == 0
    }
}
