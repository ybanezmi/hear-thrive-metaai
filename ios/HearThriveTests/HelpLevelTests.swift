import Testing
@testable import HearThrive

struct HelpLevelTests {
    let result = Simplification(
        simplified: "See Dr. Santos on Tuesday at 3:30. Do not eat after 8 the night before.",
        keyPoints: ["No food after 8"],
        preservedTerms: ["Dr. Santos", "Tuesday", "3:30", "tuesday"]
    )

    @Test func splitsSimplifiedIntoSentencesKeepingAbbreviationsAndTimes() {
        #expect(ParaphrasePresentation.sentences(result.simplified) == [
            "See Dr. Santos on Tuesday at 3:30.",
            "Do not eat after 8 the night before.",
        ])
    }

    @Test func keepsTextWithoutFinalPunctuation() {
        #expect(ParaphrasePresentation.sentences("Come at noon") == ["Come at noon"])
    }

    @Test func keywordsAreDedupedPreservedTerms() {
        #expect(ParaphrasePresentation.keywords(result) == ["Dr. Santos", "Tuesday", "3:30"])
    }

    @Test func keywordsFallBackToKeyPoints() {
        var r = result
        r.preservedTerms = []
        #expect(ParaphrasePresentation.keywords(r) == ["No food after 8"])
    }
}
