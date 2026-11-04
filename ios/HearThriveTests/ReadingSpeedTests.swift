import AVFoundation
import Testing
@testable import HearThrive

struct ReadingSpeedTests {
    @Test func slowerSpeedsSpeakSlowerAndPauseLonger() {
        let rates = ReadingSpeed.allCases.map(\.rate)
        let pauses = ReadingSpeed.allCases.map(\.pauseAfterSentence)
        #expect(rates == rates.sorted())
        #expect(pauses == pauses.sorted(by: >))
        #expect(rates.allSatisfy { $0 > 0 && $0 <= AVSpeechUtteranceDefaultSpeechRate })
        #expect(ReadingSpeed.normal.rate == AVSpeechUtteranceDefaultSpeechRate)
    }

    @Test func slowerSpeedsSlowTheVoiceDown() {
        let speeds = ReadingSpeed.allCases.map(\.voiceSpeed)
        #expect(speeds == speeds.sorted())
        #expect(speeds.allSatisfy { $0 > 0 && $0 <= 1 })
        #expect(ReadingSpeed.normal.voiceSpeed == 1)
    }

    @Test func storedValuesStayStable() {
        // Saved in AppStorage; renaming a case would reset the user's choice.
        #expect(ReadingSpeed.allCases.map(\.rawValue) == ["slower", "slow", "normal"])
    }
}

struct SpeechVoiceTests {
    @Test func eachVoiceHasItsOwnKokoroStyleAndGender() {
        #expect(SpeechVoice.allCases.map(\.kokoroName) == ["af_heart", "am_michael"])
        #expect(SpeechVoice.male.systemGender == .male)
        #expect(SpeechVoice.female.systemGender == .female)
    }

    @Test func storedValuesStayStable() {
        // Saved in AppStorage; renaming a case would reset the user's choice.
        #expect(SpeechVoice.allCases.map(\.rawValue) == ["female", "male"])
    }

    @Test func naturalVoiceIsOnUntilTurnedOff() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: AppSettings.naturalVoiceKey)
        defer { defaults.set(saved, forKey: AppSettings.naturalVoiceKey) }
        defaults.removeObject(forKey: AppSettings.naturalVoiceKey)
        #expect(AppSettings.naturalVoice)
        defaults.set(false, forKey: AppSettings.naturalVoiceKey)
        #expect(!AppSettings.naturalVoice)
    }
}
