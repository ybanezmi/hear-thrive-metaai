import Foundation

/// How much help the user wants on top of the exact words.
enum HelpLevel: String, CaseIterable, Identifiable {
    case off, keywords, simple

    var id: Self { self }

    var title: String {
        switch self {
        case .off: "Off"
        case .keywords: "Key words"
        case .simple: "Simple"
        }
    }
}

/// Pure, deterministic shaping of validated model output for display.
enum ParaphrasePresentation {
    /// Titles the system sentence tokenizer wrongly treats as sentence ends ("See Dr." | "Santos …").
    private static let abbreviations: Set<String> = ["dr.", "mr.", "mrs.", "ms.", "prof.", "st.", "jr.", "sr."]

    /// One sentence per line, without splitting after titles like "Dr.".
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var carry = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let s = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            let joined = carry.isEmpty ? s : carry + " " + s
            let lastWord = joined.split(separator: " ").last.map { $0.lowercased() } ?? ""
            if abbreviations.contains(lastWord) {
                carry = joined
            } else {
                result.append(joined)
                carry = ""
            }
        }
        if !carry.isEmpty { result.append(carry) }
        return result
    }

    /// Preserved terms (already checked against the transcript), deduped case-insensitively.
    /// Falls back to key points when the model listed no terms.
    static func keywords(_ result: Simplification) -> [String] {
        var seen = Set<String>()
        let unique = result.preservedTerms.filter { seen.insert($0.lowercased()).inserted }
        return unique.isEmpty ? result.keyPoints : unique
    }
}
