import FoundationModels

/// Offline simplification with Apple's on-device foundation model (Apple Intelligence).
/// Same output shape as Muse Spark, and the caller runs the same SimplificationValidator checks,
/// so an unchecked paraphrase never reaches the screen.
struct OnDeviceSimplifier {
    /// False on devices without Apple Intelligence, or while it is off or still downloading.
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { true } else { false }
    }

    func simplify(_ transcript: String) async throws -> Simplification {
        let session = LanguageModelSession(instructions: Self.instructions)
        let response = try await session.respond(to: transcript, generating: OnDeviceSimplification.self)
        let output = response.content
        return Simplification(
            simplified: output.simplified,
            keyPoints: Array(output.keyPoints.prefix(Self.keyPointsMax)),
            preservedTerms: output.preservedTerms
        )
    }

    private static let keyPointsMax = 5

    /// Mirrors SYSTEM_PROMPT in backend/src/simplify/prompt.ts.
    private static let instructions = """
        You help a person with aphasia understand what someone said to them.
        Rewrite the transcript in short, plain sentences (one idea per sentence, common words).
        Keep the meaning exactly. Never add advice, facts or opinions that are not in the transcript.
        Keep every name, number, time, date, place and negation from the transcript.
        List those exact strings, copied verbatim from the transcript, in preservedTerms.
        keyPoints: at most 5 very short points.
        """
}

@Generable
struct OnDeviceSimplification {
    @Guide(description: "The transcript in short, plain sentences, with the same meaning")
    var simplified: String
    @Guide(description: "At most 5 very short points")
    var keyPoints: [String]
    @Guide(description: "Every name, number, time, date, place and negation, copied exactly from the transcript")
    var preservedTerms: [String]
}
