import Foundation

/// What a problem's raw text normalizes to. The LLM only ever normalizes —
/// it never computes an answer. `latex` is a typeset form for the "Check my
/// answer" popup (fractions, exponents, roots, integrals, derivatives, sums);
/// division is rendered separately by `LongDivisionView`, not through LaTeX.
nonisolated struct MathExpressionExtraction: Equatable, Sendable {
    nonisolated enum Kind: String, Equatable, Sendable {
        case arithmetic
        case equation
        /// Named `notMath`, not `none` — an enum case literally named
        /// `none` collides with `Optional<Kind>.none` at every `== .none`
        /// comparison site, silently comparing against `nil` instead of
        /// this case (a real, non-obvious Swift gotcha hit while writing
        /// this type's own tests). The wire value stays `"none"`.
        case notMath = "none"
    }

    let isMath: Bool
    let kind: Kind
    /// Plain, parseable form, e.g. `"2*x + 3 = 11"` — what `PythonMathSolver`
    /// is given.
    let expression: String
    /// Only meaningful for `.equation` — the unknown to solve for.
    let variable: String
    /// Typeset form for display, e.g. `"2x + 3 = 11"` or `"\frac{1}{2}"`.
    let latex: String
}

private struct MathExpressionExtractionReply: Decodable {
    let isMath: Bool
    let kind: String
    let expression: String
    let variable: String
    let latex: String

    enum CodingKeys: String, CodingKey {
        case isMath = "is_math"
        case kind, expression, variable, latex
    }
}

/// Narrow seam for "ask a model to normalize a problem's text into a math
/// expression," so `MathExpressionExtractor` is testable without a real
/// Ollama server.
nonisolated protocol MathExpressionExtractionInferenceClient: Sendable {
    func extract(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String
}

/// Normalizes a problem's raw text — which may be voice-transcribed natural
/// language ("two x plus three equals eleven") rather than symbolic text —
/// into a plain expression `PythonMathSolver` can parse, plus a typeset
/// LaTeX form for display. Never computes the answer itself; that's
/// `PythonMathSolver`'s job, deterministically.
nonisolated struct MathExpressionExtractor {
    private let client: any MathExpressionExtractionInferenceClient
    private let modelName: String
    private let numCtx: Int

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "is_math": ["type": "boolean"],
            "kind": ["type": "string", "enum": ["arithmetic", "equation", "none"]],
            "expression": ["type": "string"],
            "variable": ["type": "string"],
            "latex": ["type": "string"],
        ],
        "required": ["is_math", "kind", "expression", "variable", "latex"],
    ]

    init(
        client: any MathExpressionExtractionInferenceClient = OllamaMathExpressionExtractionInferenceClient(),
        modelName: String = "qwen3:8b",
        numCtx: Int = 2048
    ) {
        self.client = client
        self.modelName = modelName
        self.numCtx = numCtx
    }

    /// `nil` means the extraction call itself failed or returned something
    /// unparseable — callers should fall back gracefully, same as
    /// `HomeworkAnswerChecker.lowConfidenceFallback`. A successful call
    /// with `isMath == false` is a normal, valid result: the text just
    /// isn't math.
    func extract(problemText: String, language: SupportedLanguage) async -> MathExpressionExtraction? {
        let systemPrompt = Self.buildSystemPrompt(language: language)
        guard
            let raw = try? await client.extract(systemPrompt: systemPrompt, userPrompt: problemText, modelName: modelName, numCtx: numCtx),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(MathExpressionExtractionReply.self, from: data)
        else {
            return nil
        }
        let kind = MathExpressionExtraction.Kind(rawValue: reply.kind) ?? .notMath
        return MathExpressionExtraction(
            isMath: reply.isMath,
            kind: kind,
            expression: reply.expression,
            variable: reply.variable,
            latex: reply.latex
        )
    }

    static func buildSystemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            Read the text, which may be spoken-word phrasing from voice dictation \
            ("two x plus three equals eleven") rather than symbolic notation, or a word \
            problem ("Sam has 3 more apples than Lee, and together they have 11") — for \
            a word problem, write the equation that models it, using a letter for the \
            unknown. Decide whether it states a math problem. Never compute or state \
            the answer — only normalize the problem itself. Reply with JSON only: \
            {"is_math": true or false, \
            "kind": "arithmetic" (a pure numeric expression with no unknown), \
            "equation" (has an unknown to solve for), or "none" (not math at all), \
            "expression": "<plain parseable form, e.g. 2*x + 3 = 11, or '' if not math>", \
            "variable": "<the unknown's name for an equation, e.g. x, or '' otherwise>", \
            "latex": "<typeset form, e.g. 2x + 3 = 11 or \\frac{1}{2}, or '' if not math>"}.
            """
        case .japanese:
            return """
            テキストを読んでください。音声入力による話し言葉の表現（「エックスの2倍足す3は11」など）\
            の場合もあります。数学の問題が書かれているかどうかを判断してください。答えは絶対に計算\
            したり述べたりせず、問題そのものを正規化するだけにしてください。\
            さい。文章題(「サムはリーより3個多くリンゴを持っていて、合わせて11個」など)の場合は、\
            それを表す式を、未知数を文字にして書いてください。JSONのみで返答してください: \
            {"is_math": true または false, \
            "kind": "arithmetic"（未知数のない純粋な数値式）, "equation"（解くべき未知数がある）, \
            または "none"（数学ではない）, \
            "expression": "<解析可能な平文形式。例: 2*x + 3 = 11。数学でなければ ''>", \
            "variable": "<方程式の未知数の名前。例: x。それ以外は ''>", \
            "latex": "<組版形式。例: 2x + 3 = 11 または \\frac{1}{2}。数学でなければ ''>"}.
            """
        }
    }
}
