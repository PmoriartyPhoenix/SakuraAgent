import Foundation

/// Which agents the panel should bother running for one question.
nonisolated struct EnsembleQuestionPlan: Equatable, Sendable {
    /// False sends the question straight to the main model (small talk, status checks).
    var runsAgents = true
    /// The math extractor is a model call, so it only runs for questions that look mathematical.
    var runsMathCheck = true
    /// Web search runs for every question except ones the math solver settles on its own.
    var runsWebSearch = true
    /// Cap on panel members (local + cloud); `nil` leaves the user's setting alone (at least 3 agents).
    var maximumModelMembers: Int? = nil
    /// Set when the message continues the previous turn ("explain", "how do I look this up?"),
    /// which has its own specialist agent.
    var followUp: EnsembleFollowUp? = nil

    static let everyAgent = EnsembleQuestionPlan()
    static let noAgents = EnsembleQuestionPlan(runsAgents: false, runsMathCheck: false, runsWebSearch: false, maximumModelMembers: 0)
}

/// A message that only makes sense after the previous turn.
nonisolated enum EnsembleFollowUp: Equatable, Sendable {
    /// "Explain" after a math question or answer: walk through the solved steps.
    case explainMath
    /// "How do I look this up?" about a kanji: teach the standard dictionary methods.
    case kanjiLookupMethod
    /// "How are you?": report the app's real status instead of running the panel.
    case status
}

/// Picks the agents a question deserves, without a model call: a greeting
/// needs none, every other question gets the full panel, and the web agent joins
/// every question that could use it (everything but pure math). Errs toward running an agent when
/// a cue is ambiguous — skipping one costs accuracy, running one only time.
nonisolated enum EnsembleQuestionPlanner {
    private static let freshnessCues = [
        "latest", "news", "today", "tonight", "yesterday", "this week", "this month", "this year",
        "right now", "currently", "current ", "recent", "weather", "forecast", "stock price", "score",
        "price of", "how much does", "release date", "who won", "search", "look up", "google",
        "http://", "https://", "www.", "2025", "2026", "2027",
        "breaking news", "headline", "trending", "exchange rate", "bitcoin", "election", "standings",
        "opening hours", "open now", "this weekend", "latest version", "release notes", "who is the current",
        "最新", "ニュース", "今日", "今週", "現在", "天気", "株価", "検索", "調べて",
        "天気予報", "為替", "速報", "営業時間",
    ]

    /// Questions about real people and films are facts a local model may misremember, so they
    /// get the web agent and a full panel. Stable facts like a capital city stay local.
    private static let factualLookupCues = [
        "who is ", "who was ", "who are ", "who plays", "who played", "who stars", "who directed", "who wrote",
        "actor", "actress", "singer", "author of", "director of", "movie", "movies", "film", "films", "filmography",
        "biography", "born", "died", "how old is", "tell me about",
        "誰", "俳優", "女優", "映画", "生まれ",
    ]

    private static let mathCues = [
        "solve", "integral", "integrate", "derivative", "differentiate", "simplify", "factor", "expand",
        "equation", "limit of", "sqrt", "square root", "polynomial", "matrix", "calculate", "∫", "√", "^", "=",
        "percent", "%", "×", "÷", "logarithm", "quadratic", "slope of", "probability", "average of",
        "area of", "perimeter", "volume of",
        "計算", "方程式", "微分", "積分", "因数分解", "確率", "平均", "面積", "割合",
    ]

    private static let explainCues = [
        "explain", "step by step", "show the steps", "show me the steps", "show your work", "walk me through",
        "how did you get", "how do you get", "how did you solve", "what are the steps", "why",
        "説明", "途中式", "なぜ", "どうして", "手順", "ステップ", "解き方",
    ]

    private static let kanjiLookupCues = [
        "look up", "look it up", "find it", "find this", "how do i find", "how can i find", "radical", "stroke",
        "調べ方", "引き方", "部首", "画数", "どうやって調べ", "どうやって引",
    ]

    /// Follow-ups are short; a long message that says "explain" is a fresh question.
    private static let maximumFollowUpCharacters = 80

    static func plan(
        for question: String,
        hasImage: Bool,
        previousQuestion: String? = nil,
        previousReply: String? = nil,
        keywordRules: [EnsembleKeywordRule] = []
    ) -> EnsembleQuestionPlan {
        // An attached image needs the vision agent and everything that follows it.
        if hasImage { return .everyAgent }
        let userKeywords = Dictionary(grouping: keywordRules, by: \.classification).mapValues { $0.map(\.keyword) }
        let statusPhrases = Set((userKeywords[.status] ?? []).map(ConversationalIntentDetector.normalized))
        if ConversationalIntentDetector.isStatusRequest(question, extraPhrases: statusPhrases) {
            return EnsembleQuestionPlan(runsAgents: true, runsMathCheck: false, runsWebSearch: false, maximumModelMembers: 0, followUp: .status)
        }
        let smallTalkPhrases = Set((userKeywords[.smallTalk] ?? []).map(ConversationalIntentDetector.normalized))
        if ConversationalIntentDetector.isConversational(question, extraPhrases: smallTalkPhrases) { return .noAgents }

        let lowercased = question.lowercased()
        if let followUp = followUp(for: lowercased, previousQuestion: previousQuestion, previousReply: previousReply) {
            return EnsembleQuestionPlan(
                runsAgents: true,
                runsMathCheck: followUp == .explainMath,
                runsWebSearch: false,
                maximumModelMembers: nil,
                followUp: followUp
            )
        }

        let hasWebCue = contains(freshnessCues + (userKeywords[.freshFacts] ?? []), in: lowercased)
            || asksAboutNamedThing(question, lowercased: lowercased)
        let wantsMath = looksMathematical(lowercased) || contains(userKeywords[.math] ?? [], in: lowercased)

        // The web agent joins any question it could help with — which is any question the Python
        // math solver won't settle on its own. A clear web cue still searches a math-looking question.
        let wantsWeb = hasWebCue || !wantsMath

        return EnsembleQuestionPlan(
            runsAgents: true,
            runsMathCheck: wantsMath,
            runsWebSearch: wantsWeb,
            // Every non-deterministic question gets the whole panel (the user's agent count, at least 3).
            maximumModelMembers: nil
        )
    }

    /// A question about a real person or film ("who plays Gandalf", "tell me about Ian McKellen"):
    /// something the web can confirm and a local model may misremember.
    static func asksAboutNamedThing(_ question: String, lowercased: String) -> Bool {
        contains(factualLookupCues, in: lowercased)
    }

    /// Digits, math words or math symbols. Cheap and generous — the solver has the final say.
    static func looksMathematical(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return contains(mathCues, in: lowercased) || lowercased.contains { $0.isNumber }
    }

    /// Short "explain" / "how do I look this up" messages that continue a math or kanji turn.
    /// The agents verify the guess (the solver must solve it, the dictionary must know the
    /// kanji) and the panel carries on normally when they can't.
    private static func followUp(for lowercased: String, previousQuestion: String?, previousReply: String?) -> EnsembleFollowUp? {
        guard lowercased.count <= maximumFollowUpCharacters else { return nil }
        let previousQuestion = previousQuestion ?? ""
        let previousReply = previousReply ?? ""

        // Kanji in a plain "explain" message proves nothing (any Japanese sentence has kanji),
        // so a bare explain needs the previous turn to have been a kanji lookup; an explicit
        // lookup cue ("how do I look this up", 部首) only needs a kanji in either message.
        let previousWasKanjiLookup = DeterministicLookupAgent.containsKanji(previousQuestion)
            && !DeterministicLookupAgent.lookupSubject(in: previousQuestion).isEmpty
        let hasKanji = DeterministicLookupAgent.containsKanji(lowercased) || previousWasKanjiLookup
        if hasKanji, contains(kanjiLookupCues, in: lowercased) { return .kanjiLookupMethod }
        if previousWasKanjiLookup, contains(explainCues, in: lowercased) { return .kanjiLookupMethod }

        guard contains(explainCues, in: lowercased) else { return nil }
        // The question or the answer was math: only the question's digits count, since a
        // prose reply is full of numbers ("3 reasons") but rarely of math words or symbols.
        let previousWasMath = looksMathematical(previousQuestion) || contains(mathCues, in: previousReply.lowercased())
        return looksMathematical(lowercased) || previousWasMath ? .explainMath : nil
    }

    private static func contains(_ cues: [String], in text: String) -> Bool {
        cues.contains { text.contains($0) }
    }
}
