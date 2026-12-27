import Foundation

/// The Music settings people can change, kept in one place so the Settings screen and the Music window agree.
/// Each value is read when it is needed, so a change in Settings applies the next time something starts.
nonisolated struct MusicSettings: Sendable {
    nonisolated static let allowTranscriptionKey = "SakuraAgent.Music.AllowAutomaticTranscription"
    nonisolated static let tempoPercentKey = "SakuraAgent.Music.TempoPercent"
    nonisolated static let hintLevelKey = "SakuraAgent.Music.HintLevel"
    nonisolated static let waitForMeKey = "SakuraAgent.Music.WaitForMe"
    nonisolated static let countInSecondsKey = "SakuraAgent.Music.CountInSeconds"
    nonisolated static let promptToTuneKey = "SakuraAgent.Music.PromptToTune"
    nonisolated static let defaultInstrumentKey = "SakuraAgent.Music.DefaultInstrument"

    static let tempoPercentRange = 50...100
    static let countInSecondsRange = 0...6

    private let defaults: UserDefaultsBox

    init(defaults: UserDefaults = .standard) {
        self.defaults = UserDefaultsBox(defaults)
    }

    /// Whether the app may turn a recording into notes. Off until the person turns it on, because
    /// a transcription is a best guess that needs checking, not a finished score.
    var allowsAutomaticTranscription: Bool {
        get { defaults.value.bool(forKey: Self.allowTranscriptionKey) }
        nonmutating set { defaults.value.set(newValue, forKey: Self.allowTranscriptionKey) }
    }

    /// How fast Play Along starts, as a share of the written tempo (50...100; 100 by default).
    var tempoPercent: Int {
        get { Self.clamp(defaults.value.object(forKey: Self.tempoPercentKey) as? Int ?? 100, Self.tempoPercentRange) }
        nonmutating set { defaults.value.set(Self.clamp(newValue, Self.tempoPercentRange), forKey: Self.tempoPercentKey) }
    }

    /// How much help Learn to Write starts with.
    var hintLevel: WriteHintLevel {
        get { WriteHintLevel(rawValue: defaults.value.object(forKey: Self.hintLevelKey) as? Int ?? 0) ?? .pitchName }
        nonmutating set { defaults.value.set(newValue.rawValue, forKey: Self.hintLevelKey) }
    }

    /// Whether Play Along waits for the right note instead of moving with the tempo.
    var waitForMe: Bool {
        get { defaults.value.bool(forKey: Self.waitForMeKey) }
        nonmutating set { defaults.value.set(newValue, forKey: Self.waitForMeKey) }
    }

    /// Quiet seconds before the first note (0...6; 2 by default).
    var countInSeconds: Int {
        get { Self.clamp(defaults.value.object(forKey: Self.countInSecondsKey) as? Int ?? 2, Self.countInSecondsRange) }
        nonmutating set { defaults.value.set(Self.clamp(newValue, Self.countInSecondsRange), forKey: Self.countInSecondsKey) }
    }

    /// Whether the Music window suggests tuning first, once each time it opens. On by default.
    var promptsToTuneFirst: Bool {
        get { defaults.value.object(forKey: Self.promptToTuneKey) as? Bool ?? true }
        nonmutating set { defaults.value.set(newValue, forKey: Self.promptToTuneKey) }
    }

    /// The instrument the Music window starts with: piano or clarinet.
    var defaultInstrument: InstrumentChoice {
        get {
            let stored = (defaults.value.string(forKey: Self.defaultInstrumentKey)).flatMap(InstrumentChoice.init(rawValue:))
            return stored == .clarinet ? .clarinet : .piano
        }
        nonmutating set { defaults.value.set((newValue == .clarinet ? InstrumentChoice.clarinet : .piano).rawValue, forKey: Self.defaultInstrumentKey) }
    }

    /// The Play Along settings a new run starts with.
    var playAlongSettings: PlayAlongSettings {
        var settings = PlayAlongSettings()
        settings.tempoScale = Double(tempoPercent) / 100
        settings.countInSeconds = Double(countInSeconds)
        settings.waitForMe = waitForMe
        return settings
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int { min(max(value, range.lowerBound), range.upperBound) }
}

/// `UserDefaults` is safe to share between threads, but is not marked so.
nonisolated struct UserDefaultsBox: @unchecked Sendable {
    let value: UserDefaults
    init(_ value: UserDefaults) { self.value = value }
}
