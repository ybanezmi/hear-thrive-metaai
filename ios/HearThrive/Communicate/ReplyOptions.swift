import Foundation

/// Communicate: the replies offered under the simpler words. Pure logic, so it can be tested.
enum ReplyOptions {
    /// Always shown, always in this order, so they're found by habit.
    static let quick = ["Yes", "No", "I don't know", "Please say it again"]

    /// The most responses one section shows, so a section stays quick to scan.
    static let sectionMax = 5
    static let suggestedMax = 3
    static let replyMaxChars = 60

    static func capped(_ replies: [String]) -> [String] {
        Array(replies.prefix(sectionMax))
    }

    /// Muse Spark's suggested replies, if every one passes the checks; otherwise none, so only the fixed
    /// replies show. Mirrors the reply checks in the Worker.
    static func suggested(_ result: Simplification, source: String) -> [String] {
        let replies = (result.suggestedReplies ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !replies.isEmpty, replies.count <= suggestedMax else { return [] }
        let sourceNumbers = SimplificationValidator.numbers(in: source)
        let fixedKeys = Set(quick.map { $0.lowercased() })
        var seen = Set<String>()
        for reply in replies {
            let key = reply.lowercased()
            guard
                !reply.isEmpty,
                reply.count <= replyMaxChars,
                // A reply may not bring in a number or time that wasn't said.
                SimplificationValidator.numbers(in: reply).isSubset(of: sourceNumbers),
                !fixedKeys.contains(key),
                seen.insert(key).inserted
            else { return [] }
        }
        return replies
    }
}
