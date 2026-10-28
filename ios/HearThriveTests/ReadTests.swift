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
    @Test func sendsThePhotoAsBase64() throws {
        let client = BackendClient(baseURL: URL(string: "http://192.168.1.2:8787")!, appToken: "t")
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let request = try client.readRequest(jpeg: jpeg)
        #expect(request.url?.absoluteString == "http://192.168.1.2:8787/read")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-App-Token") == "t")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.httpBody))
        #expect(body == ["image": jpeg.base64EncodedString()])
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

    @Test func shrinksASmallFileThatIsStillHighResolution() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // One flat colour: a tiny file at 3000 x 4000 pixels.
        let flat = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 4000), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 4000))
        }
        let small = try #require(flat.jpegData(compressionQuality: 0.5))
        #expect(small.count <= JPEG.maxBytes)
        let fittedData = try #require(JPEG.fit(small))
        let fitted = try #require(UIImage(data: fittedData))
        #expect(max(fitted.size.width, fitted.size.height) <= JPEG.maxLongSide)

        let alreadyFine = try #require(UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600), format: format)
            .image { _ in }.jpegData(compressionQuality: 0.8))
        #expect(JPEG.fit(alreadyFine) == alreadyFine)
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
        let model = ReadModel(camera: FakeCamera(), speaker: Speaker(), reader: { _ in .ok(good) }, isOffline: { false })
        await model.read()
        #expect(model.state == .done(.read(good), source: .museSpark))
    }

    @Test func explainsCameraProblemsInPlainWords() async {
        let camera = FakeCamera()
        let model = ReadModel(camera: camera, speaker: Speaker(), reader: { _ in .ok(good) }, isOffline: { false })

        camera.result = .failure(.noCameraPermission)
        await model.read()
        #expect(model.state == .failed(ReadModel.noPermissionMessage))

        camera.result = .failure(.updateRequired)
        await model.read()
        #expect(model.state == .failed(ReadModel.updateMessage))

        camera.result = .failure(.captureFailed)
        await model.read()
        #expect(model.state == .failed(ReadModel.failedMessage))
    }

    @Test func offlineStaysOnTheIPhoneAndSaysSo() async {
        let model = ReadModel(
            camera: FakeCamera(),
            speaker: Speaker(),
            reader: { _ in
                Issue.record("Offline mode must not call the Worker")
                return .noText
            },
            offlineReader: { _ in .ok(good) },
            isOffline: { true }
        )
        await model.read()
        #expect(model.state == .done(.read(good), source: .onDeviceRead))
    }

    @Test func offlineChecksTheSimplerWordsTheSameWay() async {
        var changed = good
        changed.simplified = "The clinic is open Tuesday and Wednesday at 9:00."
        let dropped = changed
        let model = ReadModel(
            camera: FakeCamera(), speaker: Speaker(), reader: nil,
            offlineReader: { _ in .ok(dropped) }, isOffline: { true }
        )
        await model.read()
        #expect(model.state == .done(.copiedOnly(seenText), source: .onDeviceRead))
        #expect(SimplificationSource.onDeviceRead.label == "Copied and simplified on this iPhone")
    }

    @Test func offlineFindsNoTextInABlankPhoto() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }
        let jpeg = try #require(blank.jpegData(compressionQuality: 0.8))
        #expect(try await OnDeviceReader().read(jpeg) == .noText)
    }

    @Test func readsAPhotoFromTheIPhoneCameraWithoutGlasses() async {
        let photo = Data([0xFF, 0xD8, 0xFF, 0x01])
        let model = ReadModel(camera: nil, speaker: Speaker(), reader: { jpeg in
            #expect(jpeg == photo)
            return .ok(good)
        }, isOffline: { false })
        #expect(!model.usesGlasses)
        // Without glasses there is nothing for start() to take a photo with.
        model.start()
        #expect(model.state == .idle)
        await model.read(photo: photo)
        #expect(model.state == .done(.read(good), source: .museSpark))
    }

    @Test func fallsBackToTryAgainWhenTheWorkerFails() async {
        let model = ReadModel(camera: FakeCamera(), speaker: Speaker(), reader: { _ in
            throw BackendClient.ClientError.badStatus(502)
        }, isOffline: { false })
        await model.read()
        #expect(model.state == .failed("Couldn't read that. Try again."))
    }
}
