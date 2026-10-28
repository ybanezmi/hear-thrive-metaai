import Foundation
import Testing
@testable import HearThrive

/// Synthetic conversation only. Keep in step with the Worker's reply checks.
struct ReplyOptionsTests {
    private let source = "Can you come on Tuesday at 3:30?"

    private func result(_ replies: [String]?) -> Simplification {
        Simplification(simplified: "Come Tuesday at 3:30?", keyPoints: [], preservedTerms: ["Tuesday", "3:30"], suggestedReplies: replies)
    }

    @Test func fixedRepliesStayInTheSameOrder() {
        #expect(ReplyOptions.fixed == ["Yes", "No", "I don't know", "Please say it again"])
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
