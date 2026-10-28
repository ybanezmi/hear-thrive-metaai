import Foundation
import Testing
import UIKit
@testable import HearThrive

/// Synthetic sign text only. Same cases as backend/test/read.test.ts.
private let seenText = "Clinic not open Tuesday. Open Wednesday 9:00."
private let good = ReadResult(
    seenText: seenText,
    simplified: "The clinic is not open on Tuesday. It opens Wednesday at 9:00.",
    keyPoints: ["Not open Tuesday"],
    preservedTerms: ["Tuesday", "Wednesday", "9:00"]
)

struct ReadResponseTests {
    private func decode(_ json: String) throws -> ReadResponse {
        try JSONDecoder().decode(ReadResponse.self, from: Data(json.utf8))
    }

    @Test func decodesEveryStatus() throws {
        let ok = try decode(#"{"status":"ok","result":{"seenText":"Exit","simplified":"This is the way out.","keyPoints":[],"preservedTerms":[]}}"#)
        #expect(ok == .ok(ReadResult(seenText: "Exit", simplified: "This is the way out.", keyPoints: [], preservedTerms: [])))
        #expect(try decode(#"{"status":"no_text"}"#) == .noText)
        #expect(try decode(#"{"status":"unsafe","seenText":"Exit","reasons":["x"]}"#) == .unsafe(seenText: "Exit"))
        #expect(try decode(#"{"status":"unsafe","reasons":[]}"#) == .unsafe(seenText: nil))
        #expect(throws: DecodingError.self) { try decode(#"{"status":"maybe"}"#) }
    }
}

struct ReadValidatorTests {
    @Test func keepsSimplerWordsThatPassTheChecks() {
        #expect(ReadValidator.outcome(.ok(good)) == .read(good))
    }

    @Test func showsOnlyTheCopiedTextWhenANegationIsDropped() {
        var dropped = good
        dropped.simplified = "The clinic is open Tuesday and Wednesday at 9:00."
        #expect(ReadValidator.outcome(.ok(dropped)) == .copiedOnly(seenText))
    }

    @Test func showsOnlyTheCopiedTextWhenATermIsNotInIt() {
        var invented = good
        invented.preservedTerms = ["Friday"]
        #expect(ReadValidator.outcome(.ok(invented)) == .copiedOnly(seenText))
    }

    @Test func treatsEmptyOrTooLongCopiedTextAsNoText() {
        var empty = good
        empty.seenText = "  "
        #expect(ReadValidator.outcome(.ok(empty)) == .noText)
        #expect(ReadValidator.outcome(.unsafe(seenText: nil)) == .noText)
        #expect(ReadValidator.outcome(.unsafe(seenText: String(repeating: "a", count: 4001))) == .noText)
        #expect(ReadValidator.outcome(.unsafe(seenText: "Exit")) == .copiedOnly("Exit"))
    }
}

struct ReadRequestTests {
    @Test func sendsThePhotoAsBase64WithTheLanguage() throws {
        let client = BackendClient(baseURL: URL(string: "http://192.168.1.2:8787")!, appToken: "t")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let request = try client.readRequest(jpeg: jpeg, language: .bisaya)
        #expect(request.url?.absoluteString == "http://192.168.1.2:8787/read")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-App-Token") == "t")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.httpBody))
        #expect(body == ["image": jpeg.base64EncodedString(), "language": "bisaya"])
    }

    @Test func shrinksABigPhotoUnderTheLimit() throws {
        let size = CGSize(width: 3000, height: 4000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            for i in 0..<200 {
                UIColor(hue: CGFloat(i) / 200, saturation: 1, brightness: 1, alpha: 1).setFill()
                context.fill(CGRect(x: CGFloat(i * 15), y: CGFloat(i * 20), width: 400, height: 400))
            }
        }
        let jpeg = try #require(JPEG.fit(image))
        #expect(jpeg.count <= JPEG.maxBytes)
        #expect(jpeg.starts(with: [0xFF, 0xD8, 0xFF]))
        let decoded = try #require(UIImage(data: jpeg))
        #expect(max(decoded.size.width, decoded.size.height) <= JPEG.maxLongSide)
    }
}

@MainActor
private final class FakeCamera: GlassesCamera {
    var status: GlassesStatus = .connected
    var result: Result<Data, GlassesError> = .success(Data([0xFF, 0xD8, 0xFF]))

    func takePhoto() async throws(GlassesError) -> Data {
        try result.get()
    }
}

@MainActor
struct ReadModelTests {
    @Test func showsCheckedSimplerWords() async {
        let model = ReadModel(camera: FakeCamera(), speaker: Speaker()) { _, language in
            #expect(language == .bisaya)
            return .ok(good)
        }
        await model.read(language: .bisaya)
        #expect(model.state == .done(.read(good)))
    }

    @Test func explainsCameraProblemsInPlainWords() async {
        let camera = FakeCamera()
        let model = ReadModel(camera: camera, speaker: Speaker()) { _, _ in .ok(good) }

        camera.result = .failure(.noCameraPermission)
        await model.read(language: .english)
        #expect(model.state == .failed(ReadModel.noPermissionMessage))

        camera.result = .failure(.updateRequired)
        await model.read(language: .english)
        #expect(model.state == .failed(ReadModel.updateMessage))

        camera.result = .failure(.captureFailed)
        await model.read(language: .english)
        #expect(model.state == .failed(ReadModel.failedMessage))
    }

    @Test func fallsBackToTryAgainWhenTheWorkerFails() async {
        let model = ReadModel(camera: FakeCamera(), speaker: Speaker()) { _, _ in
            throw BackendClient.ClientError.badStatus(502)
        }
        await model.read(language: .english)
        #expect(model.state == .failed("Couldn't read that. Try again."))
    }
}
