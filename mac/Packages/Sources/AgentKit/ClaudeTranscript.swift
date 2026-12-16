import Foundation

/// Reads what Claude keeps in a session's transcript, the JSON-lines file its hooks name as
/// `transcript_path`. Only Claude's own records, never terminal output (D16).
public enum ClaudeTranscript {
    /// The name the user gave the session with `/rename`: the last `custom-title` record after `offset`.
    /// Also returns where the complete lines end, to pass as the next `offset`, so each look reads only
    /// what Claude added since. Searched from the end of a memory-mapped file.
    public static func customTitle(in file: URL, from offset: Int = 0) -> (title: String?, end: Int) {
        read(file, from: offset, find: lastTitle)
    }

    /// `customTitle` and `remoteControl` in one read.
    public static func changes(in file: URL, from offset: Int = 0) -> (
        title: String?, remoteControl: Bool?, end: Int
    ) {
        let (found, end) = read(file, from: offset) { data, range in
            (lastTitle(in: data, within: range), lastRemoteControl(in: data, within: range))
        }
        return (found?.0, found?.1, end)
    }

    /// Whether Remote Control was last turned on (true) or off (false) after `offset`, or nil if it
    /// didn't change there. On is the "/remote-control is active" status Claude records when it
    /// connects. Off is the bridge-session record with no session that Claude writes when it
    /// disconnects. A bridge-session record with a session proves nothing: a resumed run copies the
    /// last one, even when it started without Remote Control.
    public static func remoteControl(in file: URL, from offset: Int = 0) -> (isOn: Bool?, end: Int) {
        read(file, from: offset, find: lastRemoteControl)
    }

    /// The last `/rename` name anywhere in `data`, such as the end of a transcript (D42).
    static func lastTitle(in data: Data) -> String? {
        let data = Data(data)  // Indices from zero.
        return lastTitle(in: data, within: data.startIndex..<data.endIndex)
    }

    private static func lastTitle(in data: Data, within range: Range<Int>) -> String? {
        lastRecord(in: data, within: range, marker: #""custom-title""#) { record in
            guard record["type"] as? String == "custom-title",
                let title = (record["customTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !title.isEmpty
            else { return nil }
            return title
        }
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
