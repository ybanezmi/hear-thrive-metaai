/// Where the conversation is, so the Listen screen can show one main next step at a time.
enum ListenStage: Equatable {
    /// Nothing heard yet. Next: Listen.
    case ready
    /// Getting ready, listening or writing down the last words. Next: Stop listening.
    case listening
    /// Their words are here. Next: make them simpler.
    case heard
    case simplifying
    /// Simpler words, or a note to keep the exact words. With help off, the exact words alone.
    case done

    static func current(
        listening: LiveTranscriber.State,
        hasWords: Bool,
        paraphrase: ListenModel.Paraphrase,
        helpLevel: HelpLevel
    ) -> ListenStage {
        switch listening {
        case .preparing, .listening, .finishing: return .listening
        case .idle, .failed: break
        }
        switch paraphrase {
        case .loading: return .simplifying
        case .simplified, .unavailable: return .done
        case .none: break
        }
        guard hasWords else { return .ready }
        return helpLevel == .off ? .done : .heard
    }

    /// Once there are words, Listen is no longer the main step.
    var listenIsSecondary: Bool { self == .heard || self == .simplifying || self == .done }
}
