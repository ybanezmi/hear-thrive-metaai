import Foundation
import Testing
@testable import HearThrive

struct BackendClientTests {
    let client = BackendClient(baseURL: URL(string: "http://192.168.1.2:8787")!, appToken: "t")

    @Test func mapsLimitResponses() {
        let budget = Data(#"{"error":"daily budget reached"}"#.utf8)
        let rate = Data(#"{"error":"rate limited"}"#.utf8)
        #expect(BackendClient.ClientError.from(status: 429, body: budget) == .budgetReached)
        #expect(BackendClient.ClientError.from(status: 429, body: rate) == .rateLimited)
        #expect(BackendClient.ClientError.from(status: 429, body: Data()) == .rateLimited)
        #expect(BackendClient.ClientError.from(status: 502, body: Data()) == .badStatus(502))
    }

    @Test func derivesWebSocketURL() {
        #expect(client.sttURL?.absoluteString == "ws://192.168.1.2:8787/stt")
        let deployed = BackendClient(baseURL: URL(string: "https://example.workers.dev")!, appToken: "t")
        #expect(deployed.sttURL?.absoluteString == "wss://example.workers.dev/stt")
    }

    @Test func sendsTheChosenLanguageWithTheTranscript() throws {
        let request = try client.simplifyRequest(transcript: "Kaon ta.", language: .bisaya)
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.httpBody))
        #expect(body == ["transcript": "Kaon ta.", "language": "bisaya"])
        #expect(request.value(forHTTPHeaderField: "X-App-Token") == "t")
    }

    @Test func storedLanguageValuesMatchTheWorker() {
        // Stored in AppStorage and accepted by the Worker's /simplify; renaming breaks both.
        #expect(SimplerLanguage.allCases.map(\.rawValue) == ["english", "bisaya"])
    }

    @Test func sendsTheAppTokenOnTheWebSocketRequest() {
        #expect(client.sttRequest()?.value(forHTTPHeaderField: "X-App-Token") == "t")
    }
}

struct RemoteTranscriptEventTests {
    private func parse(_ json: String) -> RemoteTranscriptEvent? {
        RemoteTranscriptEvent.parse(Data(json.utf8))
    }

    @Test func parsesTheWorkerContract() {
        #expect(parse(#"{"type":"ready"}"#) == .ready)
        #expect(parse(#"{"type":"transcript","turn":"3","text":"Kuya, kaon","final":false}"#)
            == .transcript(turn: "3", text: "Kuya, kaon", isFinal: false))
        #expect(parse(#"{"type":"error","code":"budget"}"#) == .failure(.budget))
        #expect(parse(#"{"type":"error","code":"upstream"}"#) == .failure(.upstream))
    }

    @Test func ignoresUnknownAndMalformedMessages() {
        #expect(parse(#"{"type":"speaker"}"#) == nil)
        #expect(parse(#"{"type":"transcript"}"#) == nil)
        #expect(parse("not json") == nil)
    }
}

struct ListenMessagesTests {
    @Test func explainsEachLimitCalmly() {
        #expect(ListenMessages.message(for: BackendClient.ClientError.rateLimited).contains("Try again in a minute"))
        #expect(ListenMessages.message(for: BackendClient.ClientError.budgetReached).contains("paused until tomorrow"))
        #expect(ListenMessages.message(for: URLError(.notConnectedToInternet)).contains("No connection"))
    }
}
