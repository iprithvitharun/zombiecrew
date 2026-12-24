import Foundation
import Testing

@testable import AgentKit

@Suite("Claude conversations from terminals")
struct ClaudeConversationsTests {
    /// A pretend `~/.claude` with a prompt history and transcripts, and a real folder to resume in.
    private func claudeHome() throws -> (home: URL, folder: URL) {
        let base = FileManager.default.temporaryDirectory.appending(path: "crew-claude-\(UUID().uuidString)")
        let home = base.appending(path: ".claude")
        let folder = base.appending(path: "work/meal-planner")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appending(path: "sessions"), withIntermediateDirectories: true)
        let now = Date.now.timeIntervalSince1970 * 1000
        func line(_ id: String, _ folder: String, _ prompt: String, _ minutesAgo: Double) -> String {
            let record: [String: Any] = [
                "display": prompt, "project": folder, "sessionId": id, "timestamp": now - minutesAgo * 60_000,
            ]
            return String(decoding: try! JSONSerialization.data(withJSONObject: record), as: UTF8.self)
        }
        let history = [
            line("renamed", folder.path, "/model", 30),
            line("renamed", folder.path, "Plan the week's dinners", 29),
            line("renamed", folder.path, "And a shopping list", 5),
            line("plain", folder.path, "Fix the footer", 10),
            line("no-transcript", folder.path, "Lost one", 2),
            line("old", folder.path, "From last year", 60 * 24 * 90),
            line("gone", base.appending(path: "deleted").path, "Folder went away", 1),
        ]
        try history.joined(separator: "\n").write(to: home.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        // Filed the way Claude files them: the folder's path with everything but letters and digits as "-".
        let filed = String(folder.path.map { $0.isLetter || $0.isNumber ? $0 : "-" })
        let transcripts = home.appending(path: "projects/\(filed)")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        let title = #"{"type":"custom-title","customTitle":"Dinner planner","sessionId":"renamed"}"#
        let message = #"{"type":"user","message":{"role":"user","content":"hello"},"cwd":"x"}"#
        try [message, title, message].joined(separator: "\n").appending("\n")
            .write(to: transcripts.appending(path: "renamed.jsonl"), atomically: true, encoding: .utf8)
        try (message + "\n").write(to: transcripts.appending(path: "plain.jsonl"), atomically: true, encoding: .utf8)
        try (message + "\n").write(to: transcripts.appending(path: "old.jsonl"), atomically: true, encoding: .utf8)
        return (home, folder)
    }

    @Test("Recent conversations come back newest first, named by /rename, else by their first prompt")
    func recent() async throws {
        let (home, folder) = try claudeHome()
        let found = await ClaudeConversationIndex(claudeHome: home).recent()
        #expect(found.map(\.id) == ["renamed", "plain"])
        #expect(found.first?.title == "Dinner planner")
        #expect(found.first?.firstPrompt == "Plan the week's dinners", "slash commands aren't the first prompt")
        #expect(found.last?.title == "Fix the footer")
        #expect(found.allSatisfy { $0.folder == folder.path && !$0.isRunningElsewhere })
    }

    @Test("A long paste, such as dictation, is shown as what it says, not as Claude's placeholder")
    func pastes() async throws {
        let (home, folder) = try claudeHome()
        let cache = home.appending(path: "paste-cache")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try "Kept in\na file".write(to: cache.appending(path: "ab12.txt"), atomically: true, encoding: .utf8)
        let records: [[String: Any]] = [
            ["sessionId": "whole", "display": "[Pasted text #1] thanks", "pastedContents": ["1": ["content": "Make the lamp glow"]]],
            ["sessionId": "filed", "display": "See [Pasted text #2 +9 lines]", "pastedContents": ["2": ["contentHash": "ab12"]]],
            ["sessionId": "lost", "display": "[Pasted text #1]", "pastedContents": ["1": ["contentHash": "../../x"]]],
        ]
        let lines = try records.map { record in
            let all = record.merging(["project": folder.path, "timestamp": 1.0]) { first, _ in first }
            return String(decoding: try JSONSerialization.data(withJSONObject: all), as: UTF8.self)
        }
        try lines.joined(separator: "\n").write(to: home.appending(path: "history.jsonl"), atomically: true, encoding: .utf8)
        let prompts = await ClaudeConversationIndex(claudeHome: home).lastPrompts()
        #expect(prompts == ["whole": "Make the lamp glow thanks", "filed": "See Kept in a file", "lost": "[Pasted text #1]"])
    }

    @Test("Sessions get the names Claude has for them, wherever they ran")
    func names() async throws {
        let (home, _) = try claudeHome()
        let elsewhere = home.appending(path: "projects/-gone")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try (#"{"type":"ai-title","aiTitle":"Lamp colours"}"# + "\n")
            .write(to: elsewhere.appending(path: "titled.jsonl"), atomically: true, encoding: .utf8)
        let names = await ClaudeConversationIndex(claudeHome: home).names(of: ["renamed", "titled", "plain", "missing"])
        #expect(names == ["renamed": SessionName("Dinner planner", isUsers: true), "titled": SessionName("Lamp colours")])
    }

    @Test("Folders inside the app's own are left out")
    func excluded() async throws {
        let (home, folder) = try claudeHome()
        let found = await ClaudeConversationIndex(claudeHome: home).recent(
            excluding: [folder.deletingLastPathComponent().path])
        #expect(found.isEmpty)
    }

    @Test("A process that isn't running doesn't count as open elsewhere")
    func notRunning() {
        #expect(!ClaudeConversationIndex.isClaude(0))
        #expect(!ClaudeConversationIndex.isClaude(999_999))
    }

    @Test("The last thing asked in each conversation, never a slash command")
    func lastPrompts() async throws {
        let prompts = await ClaudeConversationIndex(claudeHome: try claudeHome().home).lastPrompts()
        #expect(prompts["renamed"] == "And a shopping list")
        #expect(prompts["plain"] == "Fix the footer")
    }
}
