import Foundation
import Testing
@testable import SakuraAgent

/// Remembers what the model was asked, so a test can check the instructions it was given.
private final class RecordingTextTransformClient: TextTransformInferenceClient, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedSystemPrompts: [String] = []
    let replyText: String

    init(replyText: String) {
        self.replyText = replyText
    }

    var systemPrompts: [String] { lock.withLock { recordedSystemPrompts } }

    func transform(systemPrompt: String, userPrompt: String, modelName: String, numCtx: Int) async throws -> String {
        lock.withLock { recordedSystemPrompts.append(systemPrompt) }
        return replyText
    }
}

struct StartupGreetingGeneratorTests {
    private func reply(_ text: String) -> String { #"{"result": "\#(text)"}"# }

    @Test func theTimePicksThePartOfTheDay() {
        #expect(GreetingTimeOfDay(hour: 9) == .morning)
        #expect(GreetingTimeOfDay(hour: 11, minute: 19) == .morning)
        #expect(GreetingTimeOfDay(hour: 14) == .afternoon)
        #expect(GreetingTimeOfDay(hour: 16, minute: 29) == .afternoon)
        #expect(GreetingTimeOfDay(hour: 18) == .evening)
        #expect(GreetingTimeOfDay(hour: 23) == .evening)
        #expect(GreetingTimeOfDay(hour: 2) == .evening)
    }

    @Test func atimeNearAChangeOfThePartOfTheDayIsAWelcome() {
        #expect(GreetingTimeOfDay(hour: 11, minute: 30) == .welcome)
        #expect(GreetingTimeOfDay(hour: 12, minute: 0) == .welcome)
        #expect(GreetingTimeOfDay(hour: 12, minute: 29) == .welcome)
        #expect(GreetingTimeOfDay(hour: 12, minute: 30) == .afternoon)
        #expect(GreetingTimeOfDay(hour: 16, minute: 30) == .welcome)
        #expect(GreetingTimeOfDay(hour: 17, minute: 29) == .welcome)
        #expect(GreetingTimeOfDay(hour: 17, minute: 30) == .evening)
        #expect(GreetingTimeOfDay(hour: 4, minute: 0) == .welcome)
        #expect(GreetingTimeOfDay(hour: 3, minute: 30) == .welcome)
        #expect(GreetingTimeOfDay(hour: 4, minute: 30) == .morning)
    }

    @Test func aWelcomeTellsTheModelNotToNameATimeOfDay() async {
        let client = RecordingTextTransformClient(replyText: reply("ようこそ、SakuraAgentです。"))
        let generator = StartupGreetingGenerator(client: client)
        _ = await generator.greeting(language: .japanese, timeOfDay: .welcome, modelName: "model")
        let prompt = client.systemPrompts.first ?? ""
        #expect(prompt.contains("do not name a time of day"))
        #expect(prompt.contains("ようこそ"))
        #expect(!prompt.contains("this is the welcome"))
    }

    @Test func theFixedGreetingsFitTheTimeAndLanguage() {
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .japanese, timeOfDay: .morning).hasPrefix("おはよう"))
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .japanese, timeOfDay: .afternoon).hasPrefix("こんにちは"))
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .japanese, timeOfDay: .evening).hasPrefix("こんばんは"))
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .english, timeOfDay: .morning).contains("morning"))
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .japanese, timeOfDay: .welcome).hasPrefix("ようこそ"))
        #expect(StartupGreetingGenerator.fallbackGreeting(language: .english, timeOfDay: .welcome).hasPrefix("Welcome"))
        for language in SupportedLanguage.allCases {
            for timeOfDay in GreetingTimeOfDay.allCases {
                let greetings = StartupGreetingGenerator.fallbackGreetings(language: language, timeOfDay: timeOfDay)
                #expect(greetings.count > 1)
                #expect(Set(greetings).count == greetings.count)
                #expect(greetings.allSatisfy { $0.contains("SakuraAgent") })
            }
        }
    }

    @Test func aGoodModelGreetingIsUsed() async {
        let generator = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .reply(reply("おはようございます、SakuraAgentです。今日もよろしくお願いします。"))))
        let greeting = await generator.greeting(language: .japanese, timeOfDay: .morning, modelName: "model")
        #expect(greeting == "おはようございます、SakuraAgentです。今日もよろしくお願いします。")
    }

    @Test func aFailureOrAnUnusableReplyFallsBackToAFixedGreeting() async {
        let fixed = Set(StartupGreetingGenerator.fallbackGreetings(language: .english, timeOfDay: .afternoon))
        let failing = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .fail))
        #expect(fixed.contains(await failing.greeting(language: .english, timeOfDay: .afternoon, modelName: "model")))

        let notJSON = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .reply("hello")))
        #expect(fixed.contains(await notJSON.greeting(language: .english, timeOfDay: .afternoon, modelName: "model")))

        let missingName = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .reply(reply("Good afternoon!"))))
        #expect(fixed.contains(await missingName.greeting(language: .english, timeOfDay: .afternoon, modelName: "model")))

        let wrongLanguage = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .reply(reply("こんにちは、SakuraAgentです。"))))
        #expect(fixed.contains(await wrongLanguage.greeting(language: .english, timeOfDay: .afternoon, modelName: "model")))
    }

    @Test func aFixedGreetingIsNeverTheSameAsTheLastOne() async {
        let failing = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .fail))
        let previous = StartupGreetingGenerator.fallbackGreeting(language: .japanese, timeOfDay: .morning)
        for _ in 0..<20 {
            let greeting = await failing.greeting(language: .japanese, timeOfDay: .morning, modelName: "model", avoiding: previous)
            #expect(greeting != previous)
        }
    }

    @Test func aRepeatedModelGreetingIsReplacedByAFixedOne() async {
        let line = "Good evening, I am SakuraAgent."
        let generator = StartupGreetingGenerator(client: FakeTextTransformInferenceClient(behavior: .reply(reply(line))))
        let greeting = await generator.greeting(language: .english, timeOfDay: .evening, modelName: "model", avoiding: line)
        #expect(greeting != line)
    }

    @Test func theModelIsToldTheMoodTheLanguagesManners_AndWhatToAvoid() async {
        let client = RecordingTextTransformClient(replyText: reply("こんばんは、SakuraAgentです。"))
        let generator = StartupGreetingGenerator(client: client)
        _ = await generator.greeting(language: .japanese, timeOfDay: .evening, modelName: "model", avoiding: "こんばんは！SakuraAgentです。", styleHint: "気軽に頼ってほしいという気持ちを添える")
        let prompt = client.systemPrompts.first ?? ""
        #expect(prompt.contains("丁寧語"))
        #expect(prompt.contains("気軽に頼ってほしいという気持ちを添える"))
        #expect(prompt.contains("こんばんは！SakuraAgentです。"))
        #expect(!StartupGreetingGenerator.styleHints(language: .english).isEmpty)
        #expect(StartupGreetingGenerator.styleHints(language: .japanese).count > 1)
    }

    @Test func onlyAServerOnThisMacCountsAsLocal() {
        #expect(StartupGreetingGenerator.isOnThisMac(URL(string: "http://localhost:11434")!))
        #expect(StartupGreetingGenerator.isOnThisMac(URL(string: "http://127.0.0.1:41234")!))
        #expect(StartupGreetingGenerator.isOnThisMac(URL(string: "http://[::1]:11434")!))
        #expect(!StartupGreetingGenerator.isOnThisMac(URL(string: "http://192.168.1.20:11434")!))
        #expect(!StartupGreetingGenerator.isOnThisMac(URL(string: "https://api.example.com")!))
    }

    @Test func aFixedGreetingNeedsNoModelAndAvoidsTheLastOne() {
        let previous = StartupGreetingGenerator.fallbackGreeting(language: .english, timeOfDay: .morning)
        for _ in 0..<20 {
            #expect(StartupGreetingGenerator.fixedGreeting(language: .english, timeOfDay: .morning, avoiding: previous) != previous)
        }
    }

    @Test func theModelIsGivenTheCurrentLocalTime() async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // Sunday 2026-12-13, 11:17 in Tokyo.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 11, minute: 17))!
        #expect(StartupGreetingGenerator.localTimeDescription(now: now, calendar: calendar) == "11:17 on Sunday (morning)")

        let client = RecordingTextTransformClient(replyText: reply("Good morning, I am SakuraAgent."))
        let generator = StartupGreetingGenerator(client: client)
        _ = await generator.greeting(language: .english, timeOfDay: .morning, modelName: "model", now: now)
        let prompt = client.systemPrompts.first ?? ""
        #expect(prompt.contains("current local time"))
        #expect(prompt.contains("this is the morning"))
    }

    @Test func cleaningTrimsQuotesAndRejectsLongOrMultiLineText() {
        #expect(StartupGreetingGenerator.cleaned("\"Good evening, I am SakuraAgent.\"", language: .english) == "Good evening, I am SakuraAgent.")
        #expect(StartupGreetingGenerator.cleaned("Hi\nI am SakuraAgent", language: .english) == nil)
        #expect(StartupGreetingGenerator.cleaned(String(repeating: "a", count: 200) + " SakuraAgent", language: .english) == nil)
        #expect(StartupGreetingGenerator.cleaned("   ", language: .english) == nil)
    }
}
