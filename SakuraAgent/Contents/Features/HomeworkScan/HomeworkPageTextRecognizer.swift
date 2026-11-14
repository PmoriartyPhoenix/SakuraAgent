import Foundation
import Vision

nonisolated protocol PageTextRecognizing: Sendable {
    func recognizeLines(in imageData: Data) async -> [RecognizedPageLine]
}

/// On-device OCR of a homework page with Vision's `RecognizeTextRequest`.
/// Language correction is off because it "fixes" equations ("x2" → a word);
/// the accurate path handles handwriting better than the fast one. Vision
/// reads characters, not math layout, so this is a cross-check on the vision
/// model's reading rather than the source of equation structure.
nonisolated struct VisionPageTextRecognizer: PageTextRecognizing {
    func recognizeLines(in imageData: Data) async -> [RecognizedPageLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "en"), Locale.Language(identifier: "ja")]
        guard let observations = try? await request.perform(on: imageData) else { return [] }
        return observations.compactMap { observation in
            let text = observation.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            // A 1x1 "image" makes the converted rect normalized, with the
            // origin at the top-left like SwiftUI's coordinate space.
            let rect = observation.boundingBox.toImageCoordinates(CGSize(width: 1, height: 1), origin: .upperLeft)
            return RecognizedPageLine(text: text, normalizedBounds: rect)
        }
    }
}
