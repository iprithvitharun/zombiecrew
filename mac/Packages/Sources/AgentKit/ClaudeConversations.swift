import Darwin
import Foundation

/// A Claude Code conversation from anywhere on the Mac, such as one started in Ghostty or Terminal,
/// that can be brought into a tile (D42). Claude files each conversation under the folder it was
/// started in and resumes it only from there, so it comes back in exactly that folder.
public struct ClaudeConversation: Identifiable, Hashable, Sendable {
    /// Claude's session ID, for `claude --resume`.
    public let id: String
    /// Where it was started, and where it has to resume.
    public let folder: String
    /// Its `/rename` name, else Claude's own title for it, else its first prompt.
    public let title: String
    public let firstPrompt: String
    public let lastUsed: Date
    /// A Claude process has it open right now, in a terminal or elsewhere: two would both write it.
    public let isRunningElsewhere: Bool

    public init(
        id: String, folder: String, title: String, firstPrompt: String, lastUsed: Date, isRunningElsewhere: Bool
    ) {
        self.id = id
        self.folder = folder
        self.title = title
        self.firstPrompt = firstPrompt
        self.lastUsed = lastUsed
        self.isRunningElsewhere = isRunningElsewhere
    }
}

/// Finds recent Claude conversations without reading Claude's whole store, which can run to gigabytes
/// (D42). Three light sources:
/// - `~/.claude/history.jsonl`, one line per prompt typed: the folder, the session and the time;
/// - `~/.claude/sessions/<pid>.json`, one per running Claude: its session and name;
/// - the end of each transcript (at most 1 MB), for the name Claude has for it, remembered by size and
///   date so a transcript is read again only when it grows.
/// History is only a hint: a conversation is offered only if its transcript is filed under its folder
/// and the folder still exists, since that's the only place Claude can resume it.
public actor ClaudeConversationIndex {
    private let claudeHome: URL
    private var names: [String: (size: Int, modified: Date, name: SessionName?)] = [:]
    /// How much of a transcript's end is read for its name.
    static let tailBytes = 1 << 20

    public init(claudeHome: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")) {
        self.claudeHome = claudeHome
    }

    /// Conversations used since `since`, newest first, at most `limit`, leaving out any whose folder
    /// is inside one of `excludedFolders` (the app's own copies).
    public func recent(
        since: Date = .now.addingTimeInterval(-30 * 24 * 60 * 60), limit: Int = 100, excluding excludedFolders: [String] = []
    ) -> [ClaudeConversation] {
        let live = runningSessions()
        let transcripts = transcriptFiles()
        let excluded = excludedFolders.map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        let candidates = history()
            .filter { entry in
                entry.lastUsed >= since && !excluded.contains { (entry.folder + "/").hasPrefix($0) }
            }
            .sorted { $0.lastUsed > $1.lastUsed }
        var found: [ClaudeConversation] = []
        for entry in candidates {
            guard found.count < limit else { break }
            guard let transcript = transcripts[entry.id],
                Self.isFiled(transcript, under: entry.folder),
                FileManager.default.fileExists(atPath: entry.folder)
            else { continue }
            let running = live[entry.id]
            let name = running?.name ?? self.name(of: transcript)?.text
            let prompt = Self.oneLine(entry.firstPrompt)
            found.append(
                ClaudeConversation(
                    id: entry.id, folder: entry.folder, title: name ?? Self.shortened(prompt), firstPrompt: prompt,
                    lastUsed: entry.lastUsed, isRunningElsewhere: running != nil))
        }
        return found
    }

    /// The last thing you asked in each conversation, by its ID, so a list can say what each one was.
    public func lastPrompts() -> [String: String] {
        history().reduce(into: [:]) { prompts, entry in
            if !entry.lastPrompt.isEmpty { prompts[entry.id] = Self.oneLine(entry.lastPrompt) }
        }
    }

    /// Whether a Claude process has the conversation open right now. Asked again just before bringing
    /// one in, since it may have been resumed in a terminal after the list was made.
    public func isOpenElsewhere(_ id: String) -> Bool {
        runningSessions()[id] != nil
    }

    // MARK: Sources

    struct HistoryEntry {
        let id: String
        var folder: String
        var firstPrompt: String
        /// Like `firstPrompt`, not a slash command.
        var lastPrompt = ""
        var lastUsed: Date
    }

    /// One entry per conversation from the prompt history: its folder, its first real prompt (not a
    /// slash command) and when it was last used.
    func history() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: claudeHome.appending(path: "history.jsonl")) else { return [] }
        var entries: [String: HistoryEntry] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                let id = record["sessionId"] as? String, !id.isEmpty,
                let folder = record["project"] as? String, folder.hasPrefix("/"),
                let stamp = record["timestamp"] as? Double
            else { continue }
            let prompt = shown(record).trimmingCharacters(in: .whitespacesAndNewlines)
            let used = Date(timeIntervalSince1970: stamp / 1000)
            if var entry = entries[id] {
                entry.lastUsed = max(entry.lastUsed, used)
                entry.folder = folder
                if entry.firstPrompt.isEmpty || entry.firstPrompt.hasPrefix("/"), !prompt.isEmpty, !prompt.hasPrefix("/") {
                    entry.firstPrompt = prompt
                }
                if !prompt.isEmpty, !prompt.hasPrefix("/") { entry.lastPrompt = prompt }
                entries[id] = entry
            } else {
                entries[id] = HistoryEntry(
                    id: id, folder: folder, firstPrompt: prompt, lastPrompt: prompt.hasPrefix("/") ? "" : prompt,
                    lastUsed: used)
            }
        }
        return Array(entries.values)
    }

    /// A prompt as you'd know it again. Claude writes "[Pasted text #1]" for a long paste, which is how
    /// dictation often arrives, and keeps the text beside it: whole, or in a file named by its hash.
    private func shown(_ record: [String: Any]) -> String {
        guard var text = record["display"] as? String else { return "" }
        guard text.contains("[Pasted text #"), let pastes = record["pastedContents"] as? [String: [String: Any]] else {
            return text
        }
        for (number, paste) in pastes {
            guard let label = text.range(of: #"\[Pasted text #\#(number)( \+\d+ lines)?\]"#, options: .regularExpression) else { continue }
            var words = paste["content"] as? String
            if words == nil, let hash = paste["contentHash"] as? String, hash.allSatisfy(\.isHexDigit),
                let file = try? FileHandle(forReadingFrom: claudeHome.appending(path: "paste-cache/\(hash).txt"))
            {
                // The start is plenty: it's shown on a line or two.
                words = (try? file.read(upToCount: 2000)).map { String(decoding: $0, as: UTF8.self) }
                try? file.close()
            }
            if let words, !words.isEmpty { text.replaceSubrange(label, with: words.prefix(2000)) }
        }
        return text
    }

    /// Conversations a Claude process has open right now, with the name it shows. A file whose process
    /// is gone, or whose PID now belongs to something that isn't Claude, doesn't count.
    func runningSessions() -> [String: (pid: Int32, name: String?)] {
        let folder = claudeHome.appending(path: "sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var running: [String: (pid: Int32, name: String?)] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let id = record["sessionId"] as? String,
                let pid = (record["pid"] as? NSNumber)?.int32Value,
                Self.isClaude(pid)
            else { continue }
            let name = (record["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            running[id] = (pid, name?.isEmpty == false ? name : nil)
        }
        return running
    }

    /// Every transcript by its session ID: `projects/<folder>/<id>.jsonl`.
    func transcriptFiles() -> [String: URL] {
        let projects = claudeHome.appending(path: "projects")
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        var files: [String: URL] = [:]
        for folder in folders {
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where file.pathExtension == "jsonl" {
                files[file.deletingPathExtension().lastPathComponent] = file
            }
        }
        return files
    }

    /// Whether Claude keeps this conversation under `folder`, so it can be resumed there. `/cd` moves it (D55).
    public func isFiled(_ id: String, under folder: String) -> Bool {
        transcriptFiles()[id].map { Self.isFiled($0, under: folder) } ?? false
    }

    /// The end of a conversation, whether or not it's open (D60).
    public func lastExchange(of id: String) -> (asked: String?, said: String?) {
        transcriptFiles()[id].map(ClaudeTranscript.lastExchange(in:)) ?? (nil, nil)
    }

    /// Where each of these conversations did its work, in the order it happened.
    public nonisolated func work(of ids: Set<String>) async -> [String: [HookEvent.Work]] {
        let files = await transcriptFiles().filter { ids.contains($0.key) }
        return files.mapValues { ClaudeTranscript.work(in: $0) }
    }

    /// What Claude calls each of these conversations, for the ones that have a name.
    public func names(of ids: Set<String>) -> [String: SessionName] {
        transcriptFiles().filter { ids.contains($0.key) }.compactMapValues(name(of:))
    }

    /// The latest name near the end of a transcript, read again only when the file changed.
    func name(of transcript: URL) -> SessionName? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: transcript.path),
            let size = (attributes[.size] as? NSNumber)?.intValue,
            let modified = attributes[.modificationDate] as? Date
        else { return nil }
        if let cached = names[transcript.path], cached.size == size, cached.modified == modified { return cached.name }
        let name = Self.tail(of: transcript, size: size).flatMap(ClaudeTranscript.lastName(in:))
        names[transcript.path] = (size, modified, name)
        return name
    }

    // MARK: Helpers

    /// Claude files a conversation in a folder named after where it started, every character but
    /// letters and digits turned into `-`. Compared on letters and digits only, so any other spelling
    /// Claude might use still matches.
    public static func isFiled(_ transcript: URL, under folder: String) -> Bool {
        let filed = transcript.deletingLastPathComponent().lastPathComponent
        let letters = { (text: String) in text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) } }
        return String(String.UnicodeScalarView(letters(filed))) == String(String.UnicodeScalarView(letters(folder)))
    }

    /// The last `tailBytes` of a file, starting at a line.
    static func tail(of file: URL, size: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let start = max(0, size - tailBytes)
        guard (try? handle.seek(toOffset: UInt64(start))) != nil, let data = try? handle.readToEnd() else { return nil }
        guard start > 0 else { return data }
        guard let newline = data.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
        return data[(newline + 1)...]
    }

    /// Whether a process is alive and is Claude (its own binary, or Node running it).
    static func isClaude(_ pid: Int32) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 || errno == EPERM else { return false }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let path = String(cString: buffer).lowercased()
        return path.contains("claude") || path.hasSuffix("/node")
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    static func shortened(_ text: String, to length: Int = 60) -> String {
        // A conversation of only slash commands has nothing to be named after.
        guard !text.isEmpty, !text.hasPrefix("/") else { return "Untitled conversation" }
        return text.count <= length ? text : String(text.prefix(length - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
