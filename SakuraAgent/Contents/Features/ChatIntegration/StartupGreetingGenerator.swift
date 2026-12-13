import Foundation

/// The part of the day a greeting is for.
nonisolated enum GreetingTimeOfDay: String, Sendable, CaseIterable {
    case morning
    case afternoon
    case evening
    /// Close to a change of part of day, where "good morning" or "good afternoon" could be wrong:
    /// a plain welcome is used instead.
    case welcome

    /// How close to a change of part of day (04:00, 12:00, 17:00) still counts as unclear.
    private static let uncertainMinutes = 30

    /// Morning is 04:30–11:29, afternoon 12:30–16:29, evening 17:30 until 03:29. From 30 minutes
    /// before to 30 minutes after 04:00, 12:00 and 17:00 the time is unclear, so it is `.welcome`.
    init(hour: Int, minute: Int = 0) {
        let minutesIntoDay = hour * 60 + minute
        let changeTimes = [4 * 60, 12 * 60, 17 * 60]
        if changeTimes.contains(where: { (-Self.uncertainMinutes..<Self.uncertainMinutes) ~= minutesIntoDay - $0 }) {
            self = .welcome
        } else if (4 * 60)..<(12 * 60) ~= minutesIntoDay {
            self = .morning
        } else if (12 * 60)..<(17 * 60) ~= minutesIntoDay {
            self = .afternoon
        } else {
            self = .evening
        }
    }

    init(date: Date, calendar: Calendar = .current) {
        self.init(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
    }
}

/// The line SakuraAgent greets with in an empty chat: "Hello, I am SakuraAgent",
/// said the way the time of day and the language call for (おはようございます in the
/// morning, こんにちは in the afternoon, and so on), politely and warmly, and worded
/// differently each time. The line is sent through the model to get natural, localized
/// wording; if the model is unavailable, slow or answers with something unusable, one
/// of several fixed polite greetings is used instead.
nonisolated struct StartupGreetingGenerator: Sendable {
    private let client: any TextTransformInferenceClient

    init(client: any TextTransformInferenceClient = OllamaTextTransformInferenceClient()) {
        self.client = client
    }

    /// Fixed greetings, polite and warm in each language, for when the model can't help.
    /// The first of each list is the one shown while the model's wording is on its way.
    static func fallbackGreetings(language: SupportedLanguage, timeOfDay: GreetingTimeOfDay) -> [String] {
        switch (language, timeOfDay) {
        case (.japanese, .morning):
            return ["おはようございます！SakuraAgentです。", "おはようございます。SakuraAgentです。今日もどうぞよろしくお願いします。", "おはようございます！SakuraAgentです。お手伝いできることがあれば、お気軽にお声がけください。"]
        case (.japanese, .afternoon):
            return ["こんにちは！SakuraAgentです。", "こんにちは。SakuraAgentです。何かお手伝いできることはありますか？", "こんにちは！SakuraAgentです。ご用の際は、いつでもお気軽にどうぞ。"]
        case (.japanese, .evening):
            return ["こんばんは！SakuraAgentです。", "こんばんは。SakuraAgentです。今夜もどうぞよろしくお願いします。", "こんばんは！SakuraAgentです。ゆっくりお手伝いさせていただきますね。"]
        case (.english, .morning):
            return ["Good morning! I am SakuraAgent.", "Good morning, and welcome! I'm SakuraAgent, happy to help.", "Good morning! I'm SakuraAgent. I hope your day is off to a lovely start."]
        case (.english, .afternoon):
            return ["Good afternoon! I am SakuraAgent.", "Good afternoon, and welcome! I'm SakuraAgent, glad to help.", "Good afternoon! I'm SakuraAgent. It's nice to see you."]
        case (.english, .evening):
            return ["Good evening! I am SakuraAgent.", "Good evening, and welcome! I'm SakuraAgent, happy to help.", "Good evening! I'm SakuraAgent. I hope you've had a good day."]
        case (.japanese, .welcome):
            return ["ようこそ！SakuraAgentです。", "ようこそいらっしゃいました。SakuraAgentです。どうぞよろしくお願いします。", "ようこそ！SakuraAgentです。お気軽にお声がけください。"]
        case (.english, .welcome):
            return ["Welcome! I am SakuraAgent.", "Welcome! I'm SakuraAgent, happy to help.", "Hello and welcome! I'm SakuraAgent. It's nice to see you."]
        }
    }

    /// `true` when `serverURL` points at this Mac itself. The greeting is only ever sent to a model
    /// running here, never to another machine or a cloud service.
    static func isOnThisMac(_ serverURL: URL) -> Bool {
        guard let host = serverURL.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    /// A fixed polite greeting for this language and time of day, different from `previous` where
    /// possible. Used whenever the greeting must not be sent to a model.
    static func fixedGreeting(language: SupportedLanguage, timeOfDay: GreetingTimeOfDay, avoiding previous: String?) -> String {
        let choices = fallbackGreetings(language: language, timeOfDay: timeOfDay).filter { $0 != previous }
        return choices.randomElement() ?? fallbackGreeting(language: language, timeOfDay: timeOfDay)
    }

    /// The fixed greeting shown right away (the same each time, so the screen doesn't flicker).
    static func fallbackGreeting(language: SupportedLanguage, timeOfDay: GreetingTimeOfDay) -> String {
        fallbackGreetings(language: language, timeOfDay: timeOfDay)[0]
    }

    /// Different feelings to steer each greeting toward, so they don't all read alike.
    static func styleHints(language: SupportedLanguage) -> [String] {
        switch language {
        case .japanese:
            return [
                "ていねいで落ち着いた、やさしい雰囲気にする",
                "お会いできてうれしいという気持ちを添える",
                "気軽に頼ってほしいという気持ちを添える",
                "相手を気づかう一言を添える",
                "明るく前向きな雰囲気にする",
            ]
        case .english:
            return [
                "calm, courteous and gentle",
                "mention that it is nice to see them",
                "invite them to ask for anything",
                "add a caring wish for their day",
                "bright and upbeat",
            ]
        }
    }

    /// The current local time as the model is told it, for example "11:17 on Sunday (morning)".
    static func localTimeDescription(now: Date, calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.locale = locale
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.dateFormat = "HH:mm"
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = locale
        weekdayFormatter.calendar = calendar
        weekdayFormatter.timeZone = calendar.timeZone
        weekdayFormatter.dateFormat = "EEEE"
        let timeOfDay = GreetingTimeOfDay(date: now, calendar: calendar)
        let timeAndDay = "\(timeFormatter.string(from: now)) on \(weekdayFormatter.string(from: now))"
        // Near a change of the part of the day no label is given, so the model isn't pulled toward one.
        return timeOfDay == .welcome ? timeAndDay : "\(timeAndDay) (\(timeOfDay.rawValue))"
    }

    private static func systemPrompt(language: SupportedLanguage, timeOfDay: GreetingTimeOfDay, localTime: String, styleHint: String, avoiding previous: String?) -> String {
        let manners: String
        switch language {
        case .japanese:
            manners = "Write natural, polite Japanese (丁寧語, です・ます調) with the warmth and courtesy people expect when welcoming someone. Never use casual or blunt wording."
        case .english:
            manners = "Write natural, polite, friendly English with the warmth and courtesy people expect when welcoming someone."
        }
        let languageName = language == .japanese ? "Japanese" : "English"
        let timeRule: String
        if timeOfDay == .welcome {
            timeRule = """
                The current time is close to a change of the part of the day, so do not name a time of \
                day: no good morning, afternoon or evening, and for Japanese no おはようございます, \
                こんにちは or こんばんは. Welcome the user instead, for example "Welcome" or "Hello and \
                welcome" in English and ようこそ or いらっしゃいませ in Japanese.
                """
        } else {
            timeRule = """
                The greeting must match that time of day: before noon is morning, noon until 5 pm is \
                afternoon, and 5 pm onward is evening, so this is the \(timeOfDay.rawValue). Never greet \
                with a different time of day. For Japanese use おはようございます in the morning, \
                こんにちは in the afternoon and こんばんは in the evening.
                """
        }
        var prompt = """
            You write the first line a kind assistant says when a chat opens. Rewrite the given line \
            as a pleasant, welcoming greeting in \(languageName). The user's current local time is \
            \(localTime). \(timeRule) \(manners) Keep the name SakuraAgent exactly as written. Mood for \
            this greeting: \(styleHint). Use one or two short sentences, with no quotes, no emoji and \
            no explanation. Reply with only the greeting.
            """
        if let previous, !previous.isEmpty {
            prompt += " Word it differently from this earlier greeting: \(previous)"
        }
        return prompt
    }

    /// A greeting from the model for this language and time of day, worded differently from
    /// `previous` and steered by `styleHint` (random by default) so it isn't the same each time.
    /// Falls back to a fixed polite greeting, also different from `previous` where possible.
    func greeting(
        language: SupportedLanguage,
        timeOfDay: GreetingTimeOfDay,
        modelName: String,
        avoiding previous: String? = nil,
        styleHint: String? = nil,
        now: Date = Date()
    ) async -> String {
        let hint = styleHint ?? Self.styleHints(language: language).randomElement() ?? ""
        if let raw = try? await client.transform(
            systemPrompt: Self.systemPrompt(language: language, timeOfDay: timeOfDay, localTime: Self.localTimeDescription(now: now), styleHint: hint, avoiding: previous),
            userPrompt: "Hello, I am SakuraAgent.",
            modelName: modelName,
            numCtx: 2048
        ),
            let data = raw.data(using: .utf8),
            let reply = try? JSONDecoder().decode(Reply.self, from: data),
            let cleaned = Self.cleaned(reply.result, language: language),
            cleaned != previous {
            return cleaned
        }
        return Self.fixedGreeting(language: language, timeOfDay: timeOfDay, avoiding: previous)
    }

    private struct Reply: Decodable {
        let result: String
    }

    /// Keeps a usable single greeting: trims quotes and whitespace, requires the app's name,
    /// a sensible length, and the language that was asked for (Japanese text for Japanese).
    static func cleaned(_ raw: String, language: SupportedLanguage) -> String? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'「」“”")))
        guard !trimmed.isEmpty, trimmed.count <= 120, !trimmed.contains("\n"), trimmed.contains("SakuraAgent") else { return nil }
        let hasJapanese = trimmed.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
        return (hasJapanese == (language == .japanese)) ? trimmed : nil
    }
}
