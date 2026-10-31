import Foundation
import SwiftUI
import Testing
@testable import HearThrive

/// Synthetic conversation only. Keep in step with the Worker's reply checks.
struct ReplyOptionsTests {
    private let source = "Can you come on Tuesday at 3:30?"

    private func result(_ replies: [String]?) -> Simplification {
        Simplification(simplified: "Come Tuesday at 3:30?", keyPoints: [], preservedTerms: ["Tuesday", "3:30"], suggestedReplies: replies)
    }

    @Test func suggestedRepliesCantRepeatAQuickReply() {
        #expect(ReplyOptions.suggested(result(["Maybe later", "no"]), source: source).isEmpty)
        #expect(ReplyOptions.suggested(result(["Maybe later"]), source: source) == ["Maybe later"])
    }

    @Test func aSectionShowsAtMostFive() {
        #expect(ReplyOptions.capped(["1", "2", "3", "4", "5", "6"]) == ["1", "2", "3", "4", "5"])
        #expect(ReplyOptions.capped(["1"]) == ["1"])
    }

    @Test func readAloudSaysWhatIsShown() {
        let read = ReadResult(seenText: "Closed on Sunday.", simplified: "It is closed.", keyPoints: [], preservedTerms: [])
        #expect(ReadOutcome.read(read).spokenText(helpLevel: .simple) == "It is closed.")
        #expect(ReadOutcome.read(read).spokenText(helpLevel: .off) == "Closed on Sunday.")
        #expect(ReadOutcome.copiedOnly("Closed.").spokenText(helpLevel: .simple) == "Closed.")
        #expect(ReadOutcome.noText.spokenText(helpLevel: .simple) == nil)
    }

    @Test func lensRepliesHaveShortLabels() {
        #expect(LensContent.replies.map(\.label) == ["Yes", "No", "Say it again"])
    }

    @Test func fixedRepliesStayInTheSameOrder() {
        #expect(ReplyOptions.quick == ["Yes", "No", "I don't know", "Please say it again"])
    }

    @Test func keepsSuggestedRepliesThatPassTheChecks() {
        let replies = ["Tuesday at 3:30 is fine", "Another day, please"]
        #expect(ReplyOptions.suggested(result(replies), source: source) == replies)
    }

    @Test func showsNoSuggestionsWhenAnyReplyFails() {
        // A time that wasn't said.
        #expect(ReplyOptions.suggested(result(["Yes, at 4:00", "Another day"]), source: source).isEmpty)
        // Too long.
        #expect(ReplyOptions.suggested(result([String(repeating: "a", count: 61)]), source: source).isEmpty)
        // Too many.
        #expect(ReplyOptions.suggested(result(["A", "B", "C", "D"]), source: source).isEmpty)
        // Repeats a fixed reply, or each other.
        #expect(ReplyOptions.suggested(result(["yes"]), source: source).isEmpty)
        #expect(ReplyOptions.suggested(result(["Fine", "fine"]), source: source).isEmpty)
        #expect(ReplyOptions.suggested(result([" "]), source: source).isEmpty)
    }

    @Test func worksBeforeTheWorkerSendsReplies() throws {
        #expect(ReplyOptions.suggested(result(nil), source: source).isEmpty)
        let json = #"{"simplified":"Hi.","keyPoints":[],"preservedTerms":[]}"#
        let decoded = try JSONDecoder().decode(Simplification.self, from: Data(json.utf8))
        #expect(decoded.suggestedReplies == nil)
        let withReplies = #"{"simplified":"Hi.","keyPoints":[],"preservedTerms":[],"suggestedReplies":["Hello"]}"#
        #expect(try JSONDecoder().decode(Simplification.self, from: Data(withReplies.utf8)).suggestedReplies == ["Hello"])
    }
}

struct AppAppearanceTests {
    @Test func onlySystemFollowsTheIPhone() {
        #expect(AppAppearance.system.interfaceStyle == .unspecified)
        #expect(AppAppearance.light.interfaceStyle == .light)
        #expect(AppAppearance.dark.interfaceStyle == .dark)
    }
}

/// The on-device model's term list is cleaned before the shared checks run.
struct OnDeviceCleaningTests {
    private let source = "Your appointment with Dr. Santos is on Tuesday at 3:30. Don't eat after midnight."

    @Test func dropsTermsNotInTheSourceAndBareNegations() {
        let raw = Simplification(
            simplified: "You see Dr. Santos on Tuesday at 3:30. Do not eat after midnight.",
            keyPoints: [],
            preservedTerms: ["Dr Santos", "Tuesday", "3:30", "Don't", "3:30 PM"]
        )
        let cleaned = OnDeviceSimplifier.cleaned(raw, source: source)
        #expect(cleaned.preservedTerms == ["Tuesday", "3:30"])
        #expect(SimplificationValidator.problems(source: source, output: cleaned).isEmpty)
    }

    @Test func stillCatchesASourceTermMissingFromTheSimplerWords() {
        let raw = Simplification(
            simplified: "You see the doctor on Tuesday at 3:30. Do not eat after midnight.",
            keyPoints: [],
            preservedTerms: ["Dr. Santos", "Tuesday", "3:30"]
        )
        let cleaned = OnDeviceSimplifier.cleaned(raw, source: source)
        #expect(!SimplificationValidator.problems(source: source, output: cleaned).isEmpty)
    }

    @Test func namesFailedChecksWithoutTheirText() {
        let problems = SimplificationValidator.problems(
            source: source,
            output: Simplification(simplified: "Eat any time.", keyPoints: [], preservedTerms: ["Tuesday"])
        )
        #expect(SimplificationValidator.failedChecks(problems)
            == "number missing from simplified, preserved term missing from simplified, source has a negation but simplified does not")
    }
}

/// Read aloud and each reply react only to their own speech.
@MainActor
struct SpeakerOwnershipTests {
    @Test func knowsWhichTextIsBeingSaid() {
        let speaker = Speaker()
        speaker.speak("Yes", speed: .normal, output: .outLoud)
        #expect(speaker.isSpeaking("Yes"))
        #expect(!speaker.isSpeaking("No"))
        #expect(!speaker.isSpeaking("You see Dr. Santos on Tuesday."))
        speaker.stop()
        #expect(!speaker.isSpeaking("Yes"))
    }
}

/// What the in-lens display shows: little text, from checked simpler words only.
struct LensContentTests {
    @Test func showsKeyWordsAndOneShortSentence() {
        let result = Simplification(
            simplified: "You see Dr. Santos on Tuesday at 3:30. Do not eat after midnight.",
            keyPoints: [],
            preservedTerms: ["Dr. Santos", "Tuesday", "3:30", "midnight"]
        )
        let lens = LensContent.from(result)
        #expect(lens.headline == "Dr. Santos · Tuesday · 3:30")
        #expect(lens.sentence == "You see Dr. Santos on Tuesday at 3:30.")
        #expect(lens.showsReplies)
    }

    @Test func leavesOffALongSentence() {
        let long = String(repeating: "word ", count: 30) + "end."
        let lens = LensContent.from(Simplification(simplified: long, keyPoints: ["Lunch"], preservedTerms: []))
        #expect(lens.headline == "Lunch")
        #expect(lens.sentence == nil)
    }

    @Test func followsTheListenScreen() {
        #expect(LensContent.forListen(.none, isListening: true) == .status("Listening…"))
        #expect(LensContent.forListen(.loading, isListening: false) == .status("Simplifying…"))
        #expect(LensContent.forListen(.unavailable("x"), isListening: false).showsReplies)
        #expect(LensContent.replies.map(\.spoken) == ["Yes", "No", "Please say it again"])
    }
}
