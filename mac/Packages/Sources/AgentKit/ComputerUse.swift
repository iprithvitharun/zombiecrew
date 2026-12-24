import Foundation

/// Claude lets one session at a time use the computer, and the first to use it keeps it until it exits,
/// however long ago it finished. The next one is refused, with the first eight characters of the
/// holder's conversation ID. A hook passes that on, and Claude reads the app's answer beside the refusal (D54).
public enum ComputerUse {
    /// What the hook asks the app.
    public struct Request: Equatable, Sendable {
        /// Which hook is asking: its answer has to name it.
        public let event: String
        /// How the holder's conversation ID begins.
        public let holder: String
        public let refusedAt: Date
    }

    public enum Answer: Equatable, Sendable {
        /// Tell Claude this now.
        case tell(String)
        /// Ask again in a few seconds. The text is for Claude if it takes too long.
        case wait(String)

        /// A first line for the hook, then what Claude Code reads from it.
        public func reply(to event: String) -> String {
            let (word, text) =
                switch self {
                case .tell(let text): ("tell", text)
                case .wait(let text): ("wait", text)
                }
            let output = ["hookSpecificOutput": ["hookEventName": event, "additionalContext": text]]
            let json = (try? JSONSerialization.data(withJSONObject: output, options: .sortedKeys)) ?? Data()
            return word + "\n" + String(decoding: json, as: UTF8.self)
        }
    }

    static let events: Set = ["PostToolUse", "PostToolUseFailure"]

    static func request(_ words: [String]) -> Request? {
        guard words.count == 3, events.contains(words[0]), (8...36).contains(words[1].count),
            words[1].allSatisfy({ $0.isHexDigit || $0 == "-" }), let refusedAt = TimeInterval(words[2])
        else { return nil }
        return Request(event: words[0], holder: words[1], refusedAt: Date(timeIntervalSince1970: refusedAt))
    }
}
