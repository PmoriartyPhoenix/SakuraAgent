import Foundation

/// The Music settings people can change, kept in one place so the Settings screen and the Music window agree.
nonisolated struct MusicSettings: Sendable {
    nonisolated static let allowTranscriptionKey = "SakuraAgent.Music.AllowAutomaticTranscription"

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
}

/// `UserDefaults` is safe to share between threads, but is not marked so.
nonisolated struct UserDefaultsBox: @unchecked Sendable {
    let value: UserDefaults
    init(_ value: UserDefaults) { self.value = value }
}
