import Foundation

private struct KeywordGraphReplyNode: Decodable {
    let id: String
    let label: String
    let relevance: Double
}

private struct KeywordGraphReplyEdge: Decodable {
    let source: String
    let target: String
    let prevalence: Double
}

private struct KeywordGraphReplyResultLink: Decodable {
    let resultIndex: Int
    let keywordIDs: [String]
    let relevance: Double?

    enum CodingKeys: String, CodingKey {
        case resultIndex = "result_index"
        case keywordIDs = "keyword_ids"
        case relevance
    }
}

private struct KeywordGraphReply: Decodable {
    let nodes: [KeywordGraphReplyNode]
    let edges: [KeywordGraphReplyEdge]
    let resultLinks: [KeywordGraphReplyResultLink]

    enum CodingKeys: String, CodingKey {
        case nodes, edges
        case resultLinks = "result_links"
    }
}

/// Turns a user's question plus the numbered search/document results the
/// model just saw into a keyword network graph and a per-result relevance
/// score — the structured counterpart to the plain-text answer the model
/// already gave. Mirrors `ChatTriggerRuleSuggester`'s one-shot-call shape.
nonisolated struct KeywordGraphBuilder {
    struct BuildResult {
        let graph: KeywordGraph
        /// Keyed by a pending item's `rank` (0-based, matching
        /// `PendingResultSummary.index`).
        let resultScores: [Int: (keywordIDs: Set<String>, relevance: Double?)]
    }

    private let client: any KeywordGraphInferenceClient
    private let maxNodes: Int

    init(client: any KeywordGraphInferenceClient = OllamaKeywordGraphInferenceClient(), maxNodes: Int = 14) {
        self.client = client
        self.maxNodes = maxNodes
    }

    /// `previousKeywords` are the labels of the graph currently on screen (empty
    /// for the first question). They let the model tell a follow-up from a new
    /// topic: a follow-up keeps the labels that still apply, with fresh
    /// relevance, and adds new ones; an unrelated question ignores them, which
    /// resets the graph.
    ///
    /// `nil` on any failure (empty input, call failure, malformed JSON, or
    /// a reply with no usable nodes) — callers must not keep showing the
    /// previous question's graph in that case.
    func buildGraph(
        query: String,
        items: [PendingResultSummary],
        previousKeywords: [String] = [],
        modelName: String,
        numCtx: Int = 4096,
        language: SupportedLanguage
    ) async -> BuildResult? {
        guard !items.isEmpty else { return nil }
        let listing = items
            .sorted { $0.index < $1.index }
            .map { "\($0.index + 1). \($0.title)\n\($0.snippet)" }
            .joined(separator: "\n\n")
        var userPrompt = "Original question: \(query)\n\nResults:\n\(listing)"
        if !previousKeywords.isEmpty {
            userPrompt += "\n\nKeywords of the previous question: \(previousKeywords.joined(separator: ", "))"
        }

        guard
            let raw = try? await client.generateGraph(
                systemPrompt: Self.systemPrompt(language: language)
                    + (previousKeywords.isEmpty ? "" : Self.continuityInstruction(language: language)),
                userPrompt: userPrompt,
                modelName: modelName,
                numCtx: numCtx
            ),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(KeywordGraphReply.self, from: data)
        else {
            return nil
        }

        var nodes: [KeywordNode] = []
        var nodeIDs: Set<String> = []
        var labelKeyToKeptID: [String: String] = [:]
        var idRemap: [String: String] = [:]

        for replyNode in reply.nodes {
            let trimmedLabel = replyNode.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLabel.isEmpty else { continue }
            let labelKey = trimmedLabel.lowercased()
            if let keptID = labelKeyToKeptID[labelKey] {
                idRemap[replyNode.id] = keptID
                continue
            }
            guard nodes.count < maxNodes else { continue }
            nodes.append(KeywordNode(id: replyNode.id, label: trimmedLabel, relevance: Self.clamp(replyNode.relevance)))
            labelKeyToKeptID[labelKey] = replyNode.id
            idRemap[replyNode.id] = replyNode.id
            nodeIDs.insert(replyNode.id)
        }
        guard !nodes.isEmpty else { return nil }

        var edges: [KeywordEdge] = []
        var seenEdgeKeys: Set<String> = []
        for replyEdge in reply.edges {
            guard
                let source = idRemap[replyEdge.source],
                let target = idRemap[replyEdge.target],
                source != target
            else { continue }
            let key = [source, target].sorted().joined(separator: "→")
            guard !seenEdgeKeys.contains(key) else { continue }
            seenEdgeKeys.insert(key)
            edges.append(KeywordEdge(sourceID: source, targetID: target, prevalence: Self.clamp(replyEdge.prevalence)))
        }

        let validIndexes = Set(items.map(\.index))
        var resultScores: [Int: (keywordIDs: Set<String>, relevance: Double?)] = [:]
        for link in reply.resultLinks {
            let zeroBasedIndex = link.resultIndex - 1
            guard validIndexes.contains(zeroBasedIndex) else { continue }
            let remappedIDs = Set(link.keywordIDs.compactMap { idRemap[$0] }.filter { nodeIDs.contains($0) })
            resultScores[zeroBasedIndex] = (remappedIDs, link.relevance.map(Self.clamp))
        }

        // Prevalence ranks how many of the results (web pages, documents and
        // every panel agent's answer) mention each term; it sizes the node.
        let mentionCounts = nodes.map { node in resultScores.values.filter { $0.keywordIDs.contains(node.id) }.count }
        let maxMentions = max(mentionCounts.max() ?? 0, 1)
        let sizedNodes = zip(nodes, mentionCounts).map { node, mentions in
            KeywordNode(id: node.id, label: node.label, relevance: node.relevance, prevalence: Double(mentions) / Double(maxMentions))
        }

        return BuildResult(graph: KeywordGraph(nodes: sizedNodes, edges: edges), resultScores: resultScores)
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    /// Appended to the system prompt only when a graph is already on screen.
    private static func continuityInstruction(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """


            The user message also lists the keywords of the previous question. If the new question \
            continues that topic, reuse the exact label of every previous keyword that still applies \
            (with its relevance updated for the new question) and add the new concepts. If the new \
            question is about something unrelated, ignore the previous keywords completely and build a \
            fresh graph.
            """
        case .japanese:
            return """


            ユーザーメッセージには、前の質問のキーワードも記載されています。新しい質問がその話題の\
            続きであれば、引き続き当てはまる前のキーワードは同じラベルのまま再利用し(関連度は新しい\
            質問に合わせて更新)、新しい概念を追加してください。新しい質問が無関係な話題であれば、\
            前のキーワードは完全に無視して、新しいグラフを作成してください。
            """
        }
    }

    private static func systemPrompt(language: SupportedLanguage) -> String {
        switch language {
        case .english:
            return """
            You analyze a user's question together with a numbered list of search or document results \
            and extract a keyword network: the main concepts in the results, how they relate, and which \
            results each concept comes from.

            Reply with JSON only, matching exactly this shape:
            {"nodes": [{"id": "n1", "label": "short keyword", "relevance": 0.0-1.0}], \
            "edges": [{"source": "n1", "target": "n2", "prevalence": 0.0-1.0}], \
            "result_links": [{"result_index": 1, "keyword_ids": ["n1"], "relevance": 0.0-1.0}]}

            - 4 to 14 nodes. Each "id" is a short token like "n1", "n2", unique within this reply.
            - A node's "relevance" is how central that concept is to the question, 1.0 being most central.
            - "edges" connect concepts that relate or co-occur across the results; "prevalence" is how \
            strong that connection is.
            - "result_links" maps each result's number (matching the numbered list given) to the keyword \
            ids it's about; "relevance" is how well that specific result answers the question.
            - Keep labels short (1-4 words), in the same language as the question.
            """
        case .japanese:
            return """
            ユーザーの質問と、番号付きの検索結果またはドキュメント結果のリストを分析し、キーワードの\
            ネットワークを抽出してください: 結果に含まれる主要な概念、それらの関係性、そして各概念が\
            どの結果に由来するかです。

            JSONのみで、次の形式に正確に従って回答してください:
            {"nodes": [{"id": "n1", "label": "短いキーワード", "relevance": 0.0から1.0}], \
            "edges": [{"source": "n1", "target": "n2", "prevalence": 0.0から1.0}], \
            "result_links": [{"result_index": 1, "keyword_ids": ["n1"], "relevance": 0.0から1.0}]}

            - ノードは4〜14個。各"id"は"n1"、"n2"のような短いトークンで、この回答内で一意にしてください。
            - ノードの"relevance"は、その概念が質問にとってどれだけ中心的かを示し、1.0が最も中心的です。
            - "edges"は結果全体で関連または共起する概念を結び、"prevalence"はその結びつきの強さです。
            - "result_links"は各結果の番号(与えられた番号付きリストと一致)を、それが扱うキーワードidに\
            対応付け、"relevance"はその結果が質問にどれだけよく答えているかを示します。
            - ラベルは短く(1〜4語)、質問と同じ言語にしてください。
            """
        }
    }
}
