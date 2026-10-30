import Foundation

/// What the in-lens display shows: a few key words and one short sentence, or a status line, plus three
/// replies picked with the glasses' controls. Little text, so it can be read at a glance mid-conversation.
struct LensContent: Equatable, Sendable {
    var headline: String
    var sentence: String?
    var showsReplies: Bool

    /// Short labels for the lens, and the full words the iPhone says.
    static let replies: [(label: String, spoken: String)] = [
        ("Yes", "Yes"),
        ("No", "No"),
        ("Say it again", "Please say it again"),
    ]

    /// The same three replies in the chosen language. Cebuano labels are short enough to use as they are.
    static func replies(in language: ReplyLanguage) -> [(label: String, spoken: String)] {
        switch language {
        case .english: replies
        case .cebuano: ["Oo", "Dili", "Pwede usbon?"].map { ($0, $0) }
        }
    }

    static let keywordsMax = 3
    /// Longer sentences are left off: the key words are enough at a glance.
    static let sentenceMaxChars = 80

    static func status(_ text: String, showsReplies: Bool = false) -> LensContent {
        LensContent(headline: text, sentence: nil, showsReplies: showsReplies)
    }

    /// Key words and the first short sentence of checked simpler words.
    static func from(_ result: Simplification) -> LensContent {
        let keywords = ParaphrasePresentation.keywords(result).prefix(keywordsMax)
        let first = ParaphrasePresentation.sentences(result.simplified).first
        let sentence = first.flatMap { $0.count <= sentenceMaxChars ? $0 : nil }
        guard !keywords.isEmpty else {
            return LensContent(headline: sentence ?? "Simpler words are on your phone.", sentence: nil, showsReplies: true)
        }
        return LensContent(headline: keywords.joined(separator: " · "), sentence: sentence, showsReplies: true)
    }

    /// The lens follows the Listen screen.
    static func forListen(_ paraphrase: ListenModel.Paraphrase, isListening: Bool) -> LensContent {
        if isListening { return .status("Listening…") }
        switch paraphrase {
        case .none: return .status("Ready")
        case .loading: return .status("Simplifying…")
        case .simplified(let result, _): return .from(result)
        case .unavailable: return .status("The exact words are on your phone.", showsReplies: true)
        }
    }
}
