import Foundation

/// Structured Muse Spark output, as returned by the Worker's `/simplify`.
struct Simplification: Codable, Hashable, Sendable {
    var simplified: String
    var keyPoints: [String]
    var preservedTerms: [String]
    /// Communicate: short replies the user might want to say. Only Muse Spark sends them, and the Worker
    /// may not yet; checked by ReplyOptions before they're shown.
    var suggestedReplies: [String]? = nil
}

/// Which model wrote a simplification. Shown on the card, so it's always clear where the words came from.
enum SimplificationSource: Equatable, Sendable {
    case museSpark, onDevice
    /// Offline "Read this for me": Apple Vision copied the text and Apple Intelligence simplified it.
    case onDeviceRead

    var label: String {
        switch self {
        case .museSpark: "By Meta Muse Spark"
        case .onDevice: "Made on this iPhone"
        case .onDeviceRead: "Copied and simplified on this iPhone"
        }
    }

    /// Says who copied the text when only the copied text is shown.
    var copiedLabel: String {
        switch self {
        case .museSpark: "Copied by Meta Muse Spark"
        case .onDevice, .onDeviceRead: "Copied on this iPhone"
        }
    }
}

/// Worker response: either validated output or a reason to fall back to the verbatim transcript.
enum SimplifyResponse: Decodable, Equatable, Sendable {
    case ok(Simplification)
    case unsafe(reasons: [String])

    private enum CodingKeys: String, CodingKey { case status, result, reasons }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .status) {
        case "ok": self = .ok(try c.decode(Simplification.self, forKey: .result))
        case "unsafe": self = .unsafe(reasons: try c.decodeIfPresent([String].self, forKey: .reasons) ?? [])
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .status, in: c, debugDescription: "Unknown status \(other)")
        }
    }
}

/// Second, on-device validation. Mirrors backend/src/validate.ts so a misbehaving
/// backend still can't put an unchecked paraphrase on screen.
enum SimplificationValidator {
    static let simplifiedMaxChars = 600

    static func problems(source: String, output: Simplification) -> [String] {
        var problems: [String] = []
        let src = normalize(source)
        let out = normalize(output.simplified)

        if out.isEmpty { problems.append("simplified is empty") }
        if output.simplified.count > simplifiedMaxChars { problems.append("simplified is too long") }

        for term in output.preservedTerms {
            let t = normalize(term)
            if !src.contains(t) {
                problems.append("preserved term not in source: \"\(term)\"")
            } else if !out.contains(t) {
                problems.append("preserved term missing from simplified: \"\(term)\"")
            }
        }

        let outNumbers = numbers(in: output.simplified)
        for n in numbers(in: source).subtracting(outNumbers).sorted() {
            problems.append("number missing from simplified: \(n)")
        }

        if hasNegation(source) && !hasNegation(output.simplified) {
            problems.append("source has a negation but simplified does not")
        }
        return problems
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().replacing("’", with: "'").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func numbers(in s: String) -> Set<String> {
        Set(s.matches(of: /\d+(?:[:.,]\d+)*/).map { String($0.output) })
    }

    /// Which checks failed, without the text: the part of each problem before ":" is a fixed phrase.
    static func failedChecks(_ problems: [String]) -> String {
        Set(problems.map { $0.split(separator: ":").first.map(String.init) ?? $0 }).sorted().joined(separator: ", ")
    }

    /// English, plus Cebuano (dili, di, wala, ayaw) and Tagalog (hindi, huwag) for mixed-language speech.
    static func hasNegation(_ s: String) -> Bool {
        s.contains(/(?i)\b(not|no|never|cannot|none|nothing|nobody|neither|nor|dili|di|wala|ayaw|hindi|huwag)\b|n['’]t\b/)
    }
}
