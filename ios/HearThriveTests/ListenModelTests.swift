import Foundation
import Testing
@testable import HearThrive

@MainActor
struct ListenModelTests {
    @Test func stoppingReturnsToTheButtonAndIgnoresTheLateResult() async throws {
        let model = ListenModel(client: BackendClient(
            baseURL: try #require(URL(string: "https://worker.test")),
            appToken: "test-token",
            session: .stalled
        ))
        model.transcript = "See you on Tuesday."

        let task = model.startSimplifying()
        for _ in 0..<100 where model.paraphrase != .loading { await Task.yield() }
        #expect(model.paraphrase == .loading)

        model.stopSimplifying()
        await task.value
        #expect(model.paraphrase == .none)
    }

    @Test func wordsFromAPhotoBecomeTheExactWords() async {
        let model = ListenModel(client: nil)
        model.transcript = "Older words."
        let read = ReadResult(seenText: "Exit", simplified: "This is the way out.", keyPoints: [], preservedTerms: [])

        await model.showRead(.read(read), source: .onDeviceRead)
        #expect(model.transcript == "Exit")
        #expect(model.paraphrase == .simplified(read.simplification, source: .onDeviceRead))

        await model.showRead(.copiedOnly("Wet floor"), source: .museSpark)
        #expect(model.transcript == "Wet floor")
        #expect(model.paraphrase == .unavailable(ListenMessages.keepExactWords))

        // Nothing read: keep what was there.
        await model.showRead(.noText, source: .museSpark)
        #expect(model.transcript == "Wet floor")
    }

    @Test func startOverClearsTheWordsAndTheResult() {
        let model = ListenModel(client: nil)
        model.transcript = "See you on Tuesday."
        model.paraphrase = .simplified(
            Simplification(simplified: "See you Tuesday.", keyPoints: [], preservedTerms: []),
            source: .museSpark
        )

        model.startOver()

        #expect(model.transcript.isEmpty)
        #expect(model.paraphrase == .none)
        #expect(!model.speaker.isSpeaking)
    }

    @Test func stoppingBeforeTheRequestStartsDoesNothing() async {
        let model = ListenModel(client: nil)
        model.transcript = "See you on Tuesday."

        let task = model.startSimplifying()
        model.stopSimplifying()
        await task.value
        #expect(model.paraphrase == .none)
    }
}

/// A server that never answers, so a request stays in flight until it's cancelled.
private final class StalledURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

private extension URLSession {
    static let stalled: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StalledURLProtocol.self]
        return URLSession(configuration: config)
    }()
}
