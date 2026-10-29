import FoundationModels
import os

/// Offline simplification with Apple's on-device foundation model (Apple Intelligence).
/// Same output shape as Muse Spark, and the caller runs the same SimplificationValidator checks,
/// so an unchecked paraphrase never reaches the screen.
struct OnDeviceSimplifier {
    /// False on devices without Apple Intelligence, or while it is off or still downloading.
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { true } else { false }
    }

    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "OnDeviceSimplifier")

    /// Asks once, and once more with the failed checks if the first answer doesn't pass them.
    /// The caller still validates the answer it gets back.
    func simplify(_ transcript: String) async throws -> Simplification {
        let session = LanguageModelSession(instructions: Self.instructions)
        let first = Self.cleaned(try await ask(session, transcript), source: transcript)
        let problems = SimplificationValidator.problems(source: transcript, output: first)
        guard !problems.isEmpty else { return first }
        Self.log.info("checks failed, retrying: \(SimplificationValidator.failedChecks(problems), privacy: .public)")

        let retry = """
            Your answer failed these checks:
            \(problems.joined(separator: "\n"))
            Rewrite it so it passes. Keep every number as digits and every listed term exactly as in the transcript.
            """
        let second = Self.cleaned(try await ask(session, retry), source: transcript)
        let stillFailing = SimplificationValidator.problems(source: transcript, output: second)
        if !stillFailing.isEmpty {
            Self.log.info("checks failed again: \(SimplificationValidator.failedChecks(stillFailing), privacy: .public)")
        }
        return second
    }

    private func ask(_ session: LanguageModelSession, _ prompt: String) async throws -> Simplification {
        let output = try await session.respond(to: prompt, generating: OnDeviceSimplification.self).content
        return Simplification(
            simplified: output.simplified,
            keyPoints: Array(output.keyPoints.prefix(Self.keyPointsMax)),
            preservedTerms: output.preservedTerms
        )
    }

    /// The small on-device model often lists terms it changed, or bare negations ("don't") that the
    /// simpler words say differently ("do not"). Drop those from its list before checking:
    /// - A term that isn't in the source is the model's mistake, not a word from the speaker.
    /// - Negation has its own check, which accepts any negation word.
    /// Terms that are in the source must still appear in the simpler words, and numbers are still checked.
    static func cleaned(_ result: Simplification, source: String) -> Simplification {
        let src = normalize(source)
        var cleaned = result
        cleaned.preservedTerms = result.preservedTerms.filter { term in
            let t = normalize(term)
            guard !t.isEmpty, src.contains(t) else { return false }
            let isBareNegation = SimplificationValidator.hasNegation(t) && t.split(separator: " ").count <= 2
            return !isBareNegation
        }
        return cleaned
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let keyPointsMax = 5

    /// Mirrors SYSTEM_PROMPT in backend/src/simplify/prompt.ts, with extra care for the smaller model.
    private static let instructions = """
        You help a person with aphasia understand what someone said to them.
        Rewrite the transcript in short, plain sentences (one idea per sentence, common words), in English.
        Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
        Keep every name, number, time, date, place and negation from the transcript. Write numbers and times as digits, exactly as in the transcript.
        preservedTerms: the names, numbers, times, dates and places, each copied character for character from the transcript, and each used unchanged in simplified.
        keyPoints: at most 5 very short points.
        """
}

@Generable
struct OnDeviceSimplification {
    @Guide(description: "The transcript in short, plain sentences, with the same meaning")
    var simplified: String
    @Guide(description: "At most 5 very short points")
    var keyPoints: [String]
    @Guide(description: "Every name, number, time, date and place, copied character for character from the transcript")
    var preservedTerms: [String]
}
