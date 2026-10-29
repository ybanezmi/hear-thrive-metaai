import Foundation
import Vision

/// Offline "Read this for me": copies the text with Apple Vision and simplifies it with Apple Intelligence,
/// all on this iPhone. Its answer goes through the same ReadValidator as the Worker's /read.
struct OnDeviceReader: Sendable {
    func read(_ jpeg: Data) async throws -> ReadResponse {
        let seenText = try await Self.recognizeText(in: jpeg)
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
    /// Vision lists no Filipino, Tagalog or Cebuano (checked on macOS 26.7, 2026-10-29; iOS 26 shares the
    /// framework but wasn't checked). Latin-script letters still read; language correction stays off so it
    /// doesn't "fix" Cebuano words. Online, Muse Spark reads the photo instead.
    static func recognizeText(in jpeg: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let observations = try await request.perform(on: jpeg)
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
