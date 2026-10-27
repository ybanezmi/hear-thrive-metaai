import Foundation

/// Combines text typed before listening with finalized and in-progress (volatile) speech results.
struct TranscriptBuffer: Equatable {
    private(set) var base: String
    private var finalized: [String] = []
    private var volatile = ""

    init(base: String) {
        self.base = base.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var text: String {
        ([base] + finalized + [volatile]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    mutating func update(text: String, isFinal: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFinal {
            if !t.isEmpty { finalized.append(t) }
            volatile = ""
        } else {
            volatile = t
        }
    }

    /// Ends the session. Apple's volatile text is a rough guess, so by default it isn't kept as "exact words".
    /// Muse Voice Transcribe's partial is its whole hypothesis for the turn, and a turn cut short by Stop may
    /// never get a final, so that engine keeps it.
    mutating func finish(keepingPartial: Bool = false) {
        if keepingPartial, !volatile.isEmpty { finalized.append(volatile) }
        volatile = ""
    }
}

enum AudioLevel {
    /// Maps RMS amplitude to 0...1 on a -50 dB...0 dB scale, for the listening waveform.
    static func normalized(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return min(1, max(0, (db + 50) / 50))
    }
}
