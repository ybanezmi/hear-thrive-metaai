import Testing
@testable import HearThrive

struct ListenStageTests {
    private let result = Simplification(simplified: "Come at 3.", keyPoints: [], preservedTerms: ["3"])

    @Test func startsReadyAndListens() {
        #expect(ListenStage.current(listening: .idle, hasWords: false, paraphrase: .none, helpLevel: .simple) == .ready)
        #expect(ListenStage.current(listening: .listening, hasWords: true, paraphrase: .none, helpLevel: .simple) == .listening)
        #expect(ListenStage.current(listening: .finishing, hasWords: true, paraphrase: .none, helpLevel: .simple) == .listening)
    }

    @Test func offersSimplerWordsOnceThereAreWords() {
        #expect(ListenStage.current(listening: .idle, hasWords: true, paraphrase: .none, helpLevel: .simple) == .heard)
        #expect(ListenStage.current(listening: .idle, hasWords: true, paraphrase: .loading, helpLevel: .simple) == .simplifying)
    }

    @Test func isDoneWithAResultOrWithHelpOff() {
        let simplified = ListenModel.Paraphrase.simplified(result, source: .museSpark)
        #expect(ListenStage.current(listening: .idle, hasWords: true, paraphrase: simplified, helpLevel: .simple) == .done)
        #expect(ListenStage.current(listening: .idle, hasWords: true, paraphrase: .unavailable("x"), helpLevel: .keywords) == .done)
        #expect(ListenStage.current(listening: .idle, hasWords: true, paraphrase: .none, helpLevel: .off) == .done)
    }

    @Test func listenStepsBackOnceThereAreWords() {
        #expect(!ListenStage.ready.listenIsSecondary)
        #expect(!ListenStage.listening.listenIsSecondary)
        #expect(ListenStage.heard.listenIsSecondary)
        #expect(ListenStage.done.listenIsSecondary)
    }

    @Test func explainsEachHelpLevelPlainly() {
        #expect(HelpLevel.allCases.map(\.title) == ["Exact words only", "Key words", "Simpler sentences"])
        #expect(HelpLevel.allCases.allSatisfy { !$0.explanation.isEmpty })
    }
}
