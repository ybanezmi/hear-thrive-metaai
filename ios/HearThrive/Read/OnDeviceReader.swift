import Foundation
import Vision

/// Offline "Read this for me": copies the text with Apple Vision and simplifies it with Apple Intelligence,
/// all on this iPhone. Its answer goes through the same ReadValidator as the Worker's /read.
struct OnDeviceReader: Sendable {
    func read(_ jpeg: Data, language: SimplerLanguage) async throws -> ReadResponse {
        let seenText = try await Self.recognizeText(in: jpeg, language: language)
        guard !seenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .noText }
        // Without Apple Intelligence there are no simpler words, but the copied text still helps.
        guard OnDeviceSimplifier.isAvailable else { return .unsafe(seenText: seenText) }
        do {
            let result = try await OnDeviceSimplifier().simplify(seenText)
            return .ok(ReadResult(
                seenText: seenText,
                simplified: result.simplified,
                keyPoints: result.keyPoints,
                preservedTerms: result.preservedTerms
            ))
        } catch {
            return .unsafe(seenText: seenText)
        }
    }

    /// The text in the photo, one recognised line per line, in Vision's reading order.
    /// TODO(verify): which languages Vision supports on iOS 26. Cebuano likely isn't listed, but Latin-script
    /// text usually still reads; language correction is off for Bisaya so it doesn't "fix" Cebuano words.
    static func recognizeText(in jpeg: Data, language: SimplerLanguage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = language == .english
        let observations = try await request.perform(on: jpeg)
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
