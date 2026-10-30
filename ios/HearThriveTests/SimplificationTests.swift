import Foundation
import Testing
@testable import HearThrive

struct SimplificationValidatorTests {
    let source = "Your appointment with Dr. Santos is on Tuesday at 3:30. Don't eat anything after 8."
    let good = Simplification(
        simplified: "You see Dr. Santos on Tuesday at 3:30. Do not eat after 8.",
        keyPoints: ["Appointment Tuesday 3:30"],
        preservedTerms: ["Dr. Santos", "Tuesday", "3:30"]
    )

    @Test func acceptsMeaningPreservingOutput() {
        #expect(SimplificationValidator.problems(source: source, output: good).isEmpty)
    }

    @Test func rejectsTermNotInSource() {
        var output = good
        output.preservedTerms = ["Dr. Reyes"]
        #expect(SimplificationValidator.problems(source: source, output: output).contains { $0.contains("Dr. Reyes") })
    }

    /// Mirrors the apostrophe case in backend/test/validate.test.ts.
    @Test func treatsCurlyAndStraightApostrophesAsTheSameInPreservedTerms() {
        func output(_ simplified: String, _ term: String) -> Simplification {
            Simplification(simplified: simplified, keyPoints: [], preservedTerms: [term])
        }
        #expect(SimplificationValidator.problems(source: "We meet at Lola’s place.", output: output("We meet at Lola's place.", "Lola’s")).isEmpty)
        #expect(SimplificationValidator.problems(source: "We meet at Lola's place.", output: output("We meet at Lola’s place.", "Lola's")).isEmpty)
        #expect(!SimplificationValidator.problems(source: "We meet at Lola’s place.", output: output("We meet at home.", "Lola's")).isEmpty)
    }

    @Test func rejectsDroppedNumber() {
        var output = good
        output.simplified = "You see Dr. Santos on Tuesday at 3:30. Do not eat late."
        #expect(SimplificationValidator.problems(source: source, output: output).contains { $0.contains("8") })
    }

    @Test func rejectsDroppedNegation() {
        var output = good
        output.simplified = "You see Dr. Santos on Tuesday at 3:30. Eat after 8."
        #expect(SimplificationValidator.problems(source: source, output: output).contains { $0.contains("negation") })
    }

    /// Mirrors the Cebuano negation case in backend/test/validate.test.ts.
    @Test func rejectsDroppedCebuanoNegationAndAcceptsItInEnglish() {
        let cebuano = "Dili ka mokaon after 8."
        let dropped = Simplification(simplified: "Eat after 8.", keyPoints: [], preservedTerms: [])
        let kept = Simplification(simplified: "Do not eat after 8.", keyPoints: [], preservedTerms: [])
        #expect(SimplificationValidator.problems(source: cebuano, output: dropped).contains { $0.contains("negation") })
        #expect(SimplificationValidator.problems(source: cebuano, output: kept).isEmpty)
    }
}

struct SimplifyResponseDecodingTests {
    @Test func decodesOk() throws {
        let json = #"{"status":"ok","result":{"simplified":"Hi.","keyPoints":[],"preservedTerms":[]}}"#
        let response = try JSONDecoder().decode(SimplifyResponse.self, from: Data(json.utf8))
        #expect(response == .ok(Simplification(simplified: "Hi.", keyPoints: [], preservedTerms: [])))
    }

    @Test func decodesUnsafe() throws {
        let json = #"{"status":"unsafe","reasons":["x"]}"#
        let response = try JSONDecoder().decode(SimplifyResponse.self, from: Data(json.utf8))
        #expect(response == .unsafe(reasons: ["x"]))
    }
}
