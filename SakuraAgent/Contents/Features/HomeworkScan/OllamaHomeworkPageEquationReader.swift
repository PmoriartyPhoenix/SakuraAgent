import Foundation

nonisolated protocol ImageEquationReading: Sendable {
    /// Transcribes every problem on the page. `nil` means the model failed or
    /// returned nothing usable.
    func readEquations(imageData: Data, ocrText: String, modelName: String, language: SupportedLanguage) async -> [ReadEquation]?
}

/// Asks an installed vision model to transcribe the page's problems as
/// JSON. Transcribe-only: the model is told never to solve anything, the
/// same rule `MathExpressionExtractor` follows.
nonisolated struct OllamaHomeworkPageEquationReader: ImageEquationReading {
    private let client: OllamaOneShotChatClient

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "problems": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "number": ["type": "string"],
                        "latex": ["type": "string"],
                        "expression": ["type": "string"],
                    ],
                    "required": ["number", "latex", "expression"],
                ],
            ],
        ],
        "required": ["problems"],
    ]

    init(client: OllamaOneShotChatClient = OllamaOneShotChatClient(timeout: 240)) {
        self.client = client
    }

    func readEquations(imageData: Data, ocrText: String, modelName: String, language: SupportedLanguage) async -> [ReadEquation]? {
        let systemPrompt = """
        You transcribe math homework pages. List every problem or equation on the page, in order. \
        For each give: its printed number (empty string if none), the LaTeX, and a plain-text form \
        using * for multiplication, / for division and ^ for powers (for example "2*x + 3 = 11"). \
        Transcribe exactly what is written, including any answer the student wrote. Never solve, \
        simplify or correct anything. The OCR text below may contain mistakes; trust the image.
        """
        let userPrompt = ocrText.isEmpty ? "Transcribe the problems on this page." : "OCR text (may be wrong):\n\(ocrText)"
        guard let reply = try? await client.send(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            modelName: modelName,
            numCtx: 8192,
            temperature: 0.1,
            responseSchema: Self.responseSchema,
            userImages: [imageData]
        ) else { return nil }
        return Self.decode(reply)
    }

    static func decode(_ reply: String) -> [ReadEquation]? {
        struct Reply: Decodable {
            struct Problem: Decodable { let number: String?; let latex: String?; let expression: String? }
            let problems: [Problem]
        }
        guard let data = reply.data(using: .utf8), let decoded = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        let equations = decoded.problems.compactMap { problem -> ReadEquation? in
            let expression = (problem.expression ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let latex = (problem.latex ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.isEmpty || !latex.isEmpty else { return nil }
            let number = problem.number?.trimmingCharacters(in: .whitespacesAndNewlines)
            return ReadEquation(problemNumber: number?.isEmpty == false ? number : nil, latex: latex, expression: expression)
        }
        return equations.isEmpty ? nil : equations
    }
}
