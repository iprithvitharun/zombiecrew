import Foundation

/// The question an agent's last message ends with, if it ends with one (D51). Agents mostly ask in
/// plain text, and their hooks only say the turn is over, so the message itself has to be read.
public struct ClosingQuestion: Equatable, Sendable {
    /// The sentence that asks, without its Markdown.
    public let text: String
    /// Worded as an extra ("Want me to also…?") rather than a decision ("Which one?").
    public let soundsOptional: Bool

    /// Nil when nothing in the last few lines asks the user anything.
    public init?(in message: String) {
        let lines = Self.plainLines(message).suffix(Self.linesRead)
        let sentences = lines.flatMap(Self.sentences)
        let asked = sentences.filter(Self.isQuestion)
        let decision = asked.last { !Self.soundsOptional($0) }
        if let ask = decision ?? asked.last {
            text = ask.replacingOccurrences(of: Self.codeMark, with: "?")
            soundsOptional = decision == nil
        } else if let ask = sentences.suffix(3).last(where: Self.isRequest) {
            // "Say “go” when you've signed in." asks without a question mark.
            text = ask.replacingOccurrences(of: Self.codeMark, with: "?")
            soundsOptional = false
        } else {
            return nil
        }
    }

    /// Questions are often a short list, or have a line of context after them.
    private static let linesRead = 5
    /// Stands in for a question mark inside `code`, such as a label the agent wrote: nobody asked that.
    private static let codeMark = "\u{F8FF}"

    /// Without code and quoted text, which are drafts for someone else, and without Markdown and links.
    private static func plainLines(_ message: String) -> [String] {
        var inCode = false
        var lines: [String] = []
        for line in message.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                inCode.toggle()
                continue
            }
            if inCode || line.hasPrefix(">") || line.hasPrefix("|") || line.isEmpty { continue }
            let plain =
                line
                .replacing(/\[([^\]]*)\]\([^)]*\)/) { String($0.output.1) }
                .replacing(/https?:\/\/\S+/, with: "")
                .replacing(/`([^`]*)`/) { $0.output.1.replacingOccurrences(of: "?", with: codeMark) }
                .replacing(/\*\*|__|`/, with: "")
                .replacing(/^(?:[-*•]|\d+[.)]|#+)\s+/, with: "")
                .trimmingCharacters(in: .whitespaces)
            if !plain.isEmpty { lines.append(plain) }
        }
        return lines
    }

    private static func sentences(_ line: String) -> [String] {
        var sentences: [String] = []
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in
            // Stray bullets and dashes that weren't at the start of the line.
            let words = (sentence ?? "").trimmingCharacters(in: .whitespaces).drop { "*•·–—-:".contains($0) || $0.isWhitespace }
            if !words.isEmpty { sentences.append(String(words)) }
        }
        return sentences
    }

    private static func isQuestion(_ sentence: String) -> Bool {
        guard sentence.hasSuffix("?") else { return false }
        // One inside quotes is somebody else's.
        return !sentence.hasPrefix("\"") && !sentence.hasPrefix("“")
            && sentence.count { $0 == "\"" }.isMultiple(of: 2)
            && sentence.count { $0 == "“" } == sentence.count { $0 == "”" }
    }

    /// "Tell me which…", "just say “go”", "I'm waiting on your answer". Not "you can say…" or "a check
    /// will tell me when…", which are about something else.
    private static func isRequest(_ sentence: String) -> Bool {
        sentence.contains(
            /^(?:(?:take|have) a look and )?(?:please )?(?:tell me|let me know) (?:which|what|when|whether|once|how)\b/.ignoresCase())
            || sentence.contains(/(?:^|\bthen |\bjust )(?:say|reply|tell me) ["“]/.ignoresCase())
            || sentence.contains(/\bwaiting (?:on|for) your (?:answer|reply|call|decision|approval|ok|go-ahead)/.ignoresCase())
            || sentence.contains(/\bneed your (?:answer|reply|decision|approval|ok|go-ahead)/.ignoresCase())
    }

    /// Offers more once the work is done. A choice between things is a decision however it starts, and so
    /// is starting: nothing has been done yet.
    private static func soundsOptional(_ question: String) -> Bool {
        question.contains(
            /^(?:(?:or|and|so),? )?(?:(?:do you )?want (?:me|a|an|both|that|it)|would you like (?:me|a|an)|shall i also|should i also|anything else)\b/
                .ignoresCase())
            && !question.contains(
                /^(?:(?:or|and|so),? )?(?:(?:do you )?want me|would you like me) to (?:start|begin|go ahead|proceed)\b/
                    .ignoresCase())
            && !question.contains(/\bor (?:should|would|do|leave|go|jump|keep|just|stop|start|move|is|are)\b/.ignoresCase())
    }
}
