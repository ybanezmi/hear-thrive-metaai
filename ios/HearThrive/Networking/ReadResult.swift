import Foundation

/// Muse Spark's output for "Read this for me": the text it copied from the photo, plus simpler words.
struct ReadResult: Codable, Equatable, Sendable {
    var seenText: String
    var simplified: String
    var keyPoints: [String]
    var preservedTerms: [String]

    var simplification: Simplification {
        Simplification(simplified: simplified, keyPoints: keyPoints, preservedTerms: preservedTerms)
    }
}

/// Worker response from `/read`.
enum ReadResponse: Decodable, Equatable, Sendable {
    case ok(ReadResult)
    case noText
    /// The simpler words failed the checks. seenText is there when the copied text itself was fine.
    case unsafe(seenText: String?)

    private enum CodingKeys: String, CodingKey { case status, result, seenText }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .status) {
        case "ok": self = .ok(try c.decode(ReadResult.self, forKey: .result))
        case "no_text": self = .noText
        case "unsafe": self = .unsafe(seenText: try c.decodeIfPresent(String.self, forKey: .seenText))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .status, in: c, debugDescription: "Unknown status \(other)")
        }
    }
}

/// What the app shows after a read, decided on the device from the Worker's answer.
enum ReadOutcome: Equatable, Sendable {
    /// Copied text and simpler words that passed the checks here too.
    case read(ReadResult)
    /// Only the copied text: the simpler words didn't pass the checks.
    case copiedOnly(String)
    case noText
}

/// Second, on-device check of a `/read` answer. Mirrors backend/src/read/validate.ts.
enum ReadValidator {
    static let seenTextMaxChars = 4000

    static func outcome(_ response: ReadResponse) -> ReadOutcome {
        switch response {
        case .noText:
            return .noText
        case .unsafe(let seenText):
            return copiedOnlyOrNoText(seenText)
        case .ok(let result):
            guard isUsable(result.seenText) else { return copiedOnlyOrNoText(result.seenText) }
            let problems = SimplificationValidator.problems(source: result.seenText, output: result.simplification)
            return problems.isEmpty ? .read(result) : .copiedOnly(result.seenText)
        }
    }

    private static func isUsable(_ seenText: String) -> Bool {
        !seenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seenText.count <= seenTextMaxChars
    }

    /// Too-long copied text isn't shown at all, the same as the Worker.
    private static func copiedOnlyOrNoText(_ seenText: String?) -> ReadOutcome {
        guard let seenText, isUsable(seenText) else { return .noText }
        return .copiedOnly(seenText)
    }
}
