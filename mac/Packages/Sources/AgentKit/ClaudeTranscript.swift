import Foundation

/// What an agent calls a session (D52): the name the user gave it with Claude's `/rename`, else the title
/// the agent writes itself, once, after the first message.
public struct SessionName: Equatable, Sendable {
    public let text: String
    public let isUsers: Bool

    public init(_ text: String, isUsers: Bool = false) {
        self.text = text
        self.isUsers = isUsers
    }
}

/// Reads what Claude keeps in a session's transcript, the JSON-lines file its hooks name as
/// `transcript_path`. Only Claude's own records, never terminal output (D16).
public enum ClaudeTranscript {
    /// The session's name as of the records after `offset`. Also returns where the complete lines end, to
    /// pass as the next `offset`, so each look reads only what Claude added since. Searched from the end
    /// of a memory-mapped file.
    public static func name(in file: URL, from offset: Int = 0) -> (name: SessionName?, end: Int) {
        read(file, from: offset, find: lastName)
    }

    /// `name`, `remoteControl`, and how often the conversation was compacted, in one read.
    public static func changes(in file: URL, from offset: Int = 0)
        -> (name: SessionName?, remoteControl: Bool?, compactions: Int, end: Int)
    {
        let (found, end) = read(file, from: offset) { data, range in
            (lastName(in: data, within: range), lastRemoteControl(in: data, within: range), compactions(in: data, within: range))
        }
        return (found?.0, found?.1, found?.2 ?? 0, end)
    }

    /// Claude writes one of these each time it shortens a conversation to a summary. In a message the quotes
    /// would be escaped, so it can't match there.
    private static func compactions(in data: Data, within range: Range<Int>) -> Int {
        let marker = Data(#""compact_boundary""#.utf8)
        var count = 0
        var start = range.lowerBound
        while let hit = data.range(of: marker, in: start..<range.upperBound) {
            count += 1
            start = data[hit.upperBound..<range.upperBound].firstIndex(of: newline) ?? range.upperBound
        }
        return count
    }

    /// Whether Remote Control was last turned on (true) or off (false) after `offset`, or nil if it
    /// didn't change there. On is the "/remote-control is active" status Claude records when it
    /// connects. Off is the bridge-session record with no session that Claude writes when it
    /// disconnects. A bridge-session record with a session proves nothing: a resumed run copies the
    /// last one, even when it started without Remote Control.
    public static func remoteControl(in file: URL, from offset: Int = 0) -> (isOn: Bool?, end: Int) {
        read(file, from: offset, find: lastRemoteControl)
    }

    /// Every file Claude changed and folder its commands went to in a conversation, for sessions from before
    /// the app kept count (D55). A transcript can be hundreds of megabytes: only lines with a tool are parsed.
    public static func work(in file: URL) -> [HookEvent.Work] {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return [] }
        let marker = Data(#""tool_use""#.utf8)
        var found: [HookEvent.Work] = []
        var start = data.startIndex
        while let hit = data.range(of: marker, in: start..<data.endIndex) {
            let begin = data[start..<hit.lowerBound].lastIndex(of: newline).map { $0 + 1 } ?? start
            let end = data[hit.upperBound...].firstIndex(of: newline) ?? data.endIndex
            start = end
            autoreleasepool {
                guard let record = try? JSONSerialization.jsonObject(with: data[begin..<end]) as? [String: Any],
                    record["type"] as? String == "assistant",
                    let content = (record["message"] as? [String: Any])?["content"] as? [[String: Any]]
                else { return }
                for tool in content where tool["type"] as? String == "tool_use" {
                    if let work = HookEvent.work(tool: tool["name"] as? String, input: tool["input"] as? [String: Any]) {
                        found.append(work)
                    }
                }
            }
        }
        return found
    }

    /// The last thing the user asked, and the last thing Claude said, in full. Not what its own agents said,
    /// nor the news Claude is prompted by, such as a command that ended (D60).
    public static func lastExchange(in file: URL) -> (asked: String?, said: String?) {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return (nil, nil) }
        let range = data.startIndex..<data.endIndex
        func text(_ record: [String: Any], from type: String) -> String? {
            guard record["type"] as? String == type, record["isSidechain"] as? Bool != true, record["isMeta"] as? Bool != true,
                record["isCompactSummary"] as? Bool != true
            else { return nil }
            let content = (record["message"] as? [String: Any])?["content"]
            let text =
                content as? String
                ?? (content as? [[String: Any]])?.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined(separator: "\n\n")
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        let said = lastRecord(in: data, within: range, marker: #""assistant""#) { text($0, from: "assistant") }
        let asked = lastRecord(in: data, within: range, marker: #""user""#) { record in
            // Commands, their output and other news come in tags.
            text(record, from: "user").map(HookEvent.withoutPasteTags)
                .flatMap { $0.hasPrefix("<") || $0.hasPrefix("[Request interrupted") ? nil : $0 }
        }
        return (asked, said)
    }

    /// The session's name anywhere in `data`, such as the end of a transcript (D42).
    static func lastName(in data: Data) -> SessionName? {
        let data = Data(data)  // Indices from zero.
        return lastName(in: data, within: data.startIndex..<data.endIndex)
    }

    private static func lastName(in data: Data, within range: Range<Int>) -> SessionName? {
        func last(_ type: String, _ key: String) -> String? {
            lastRecord(in: data, within: range, marker: "\"\(type)\"") { record in
                guard record["type"] as? String == type,
                    let title = (record[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !title.isEmpty
                else { return nil }
                return title
            }
        }
        return last("custom-title", "customTitle").map { SessionName($0, isUsers: true) }
            ?? last("ai-title", "aiTitle").map { SessionName($0) }
    }

    private static func lastRemoteControl(in data: Data, within range: Range<Int>) -> Bool? {
        lastRecord(in: data, within: range, marker: #""bridge"#) { record in
            if record["type"] as? String == "system", record["subtype"] as? String == "bridge_status" { return true }
            if record["type"] as? String == "bridge-session", let id = record["bridgeSessionId"] as? String, id.isEmpty
            {
                return false
            }
            return nil
        }
    }

    /// Runs `find` over the complete lines after `offset`, and says where they end.
    private static func read<T>(_ file: URL, from offset: Int, find: (Data, Range<Int>) -> T?) -> (T?, Int) {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return (nil, offset) }
        // A line still being written is left for next time.
        let complete = data.lastIndex(of: newline).map { $0 + 1 } ?? data.startIndex
        let start = min(max(offset, data.startIndex), complete)
        return (find(data, start..<complete), complete)
    }

    /// The last record in `range` that contains `marker` and that `match` accepts.
    private static func lastRecord<T>(
        in data: Data, within range: Range<Int>, marker: String, match: ([String: Any]) -> T?
    ) -> T? {
        // Just a value or key, so any key order or spacing Claude writes still matches.
        let marker = Data(marker.utf8)
        var end = range.upperBound
        while let found = data.range(of: marker, options: .backwards, in: range.lowerBound..<end) {
            let start =
                data[range.lowerBound..<found.lowerBound].lastIndex(of: newline).map { $0 + 1 } ?? range.lowerBound
            let stop = data[found.upperBound..<range.upperBound].firstIndex(of: newline) ?? range.upperBound
            // Each line once, however often the marker appears in it.
            end = start
            // Text inside a message is escaped, so a match is almost always a record. Check anyway.
            if let record = try? JSONSerialization.jsonObject(with: data[start..<stop]) as? [String: Any],
                let value = match(record)
            {
                return value
            }
        }
        return nil
    }

    private static let newline = UInt8(ascii: "\n")
}
